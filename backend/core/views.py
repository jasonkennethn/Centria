import random
import string
from datetime import timedelta
from django.utils import timezone
from django.utils.text import slugify
from django.db import transaction
from django.db.models import Count, Q, Prefetch
from django.conf import settings
from django.core.cache import cache
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from rest_framework import status, permissions, views
from rest_framework.response import Response
from rest_framework.throttling import AnonRateThrottle
from rest_framework_simplejwt.views import TokenObtainPairView
from rest_framework_simplejwt.tokens import RefreshToken

from core.models import Company, User, Role, Department, PasswordResetOTP
from core.serializers import (
    UserSerializer,
    CompanySerializer,
    RoleSerializer,
    DepartmentSerializer,
    CentriaTokenObtainPairSerializer,
    RegisterSerializer,
    ForgotPasswordSerializer,
    ResetPasswordSerializer,
)
from core.email_service import send_otp_email
from audit.models import log_activity


DEFAULT_PERMISSIONS = {
    'Owner': ['*'],
    'Admin': [
        'projects.*', 'tasks.*', 'documents.*', 'ai.*', 'approvals.*', 'integrations.*', 'team.manage'
    ],
    'Project Manager': [
        'projects.*', 'tasks.*', 'documents.read', 'documents.upload', 'ai.*', 'approvals.request'
    ],
    'Member': [
        'projects.read', 'tasks.read', 'tasks.create', 'tasks.update', 'documents.read', 'ai.use', 'approvals.request'
    ],
    'Viewer': [
        'projects.read', 'tasks.read', 'documents.read'
    ]
}


def bootstrap_company_roles(company):
    """Creates default roles for a newly registered company."""
    roles = {}
    for role_name, perms in DEFAULT_PERMISSIONS.items():
        role, _ = Role.objects.get_or_create(
            company=company,
            name=role_name,
            defaults={
                'description': f"Default {role_name} role",
                'is_system': True,
                'permissions': perms
            }
        )
        roles[role_name] = role
    return roles


def can_manage_team(user):
    """Checks whether the authenticated user can manage company users and departments."""
    if not user or not user.is_authenticated:
        return False
    if user.is_platform_admin or user.is_superuser:
        return True
    if user.role and user.role.name in ('Owner', 'Admin'):
        return True
    return user.has_perm_code('team.manage')


def bump_company_dashboard_cache(company_id):
    """Invalidates dashboard cache entries for a company by incrementing its version token."""
    if not company_id:
        return
    ver_key = f"dash_ver_{company_id}"
    try:
        current = cache.get(ver_key, 1)
        cache.set(ver_key, int(current) + 1, timeout=86400)
    except Exception:
        pass


def _team_queryset(company):
    from projects.models import Project, Task
    return User.objects.filter(company=company).select_related(
        'role', 'department', 'company'
    ).prefetch_related(
        Prefetch('assigned_projects', queryset=Project.objects.filter(company=company)),
        Prefetch('led_projects', queryset=Project.objects.filter(company=company)),
        Prefetch('assigned_tasks', queryset=Task.objects.filter(company=company).select_related('project')),
    )


def _assign_projects_and_tasks(company, actor, target_user, project_ids=None, task_ids=None, new_tasks=None, sync_projects=False):
    """Assigns projects and tasks within the company to target_user."""
    from projects.models import Project, Task

    assigned_project_names = []
    if project_ids is not None:
        valid_projects = list(Project.objects.filter(company=company, id__in=project_ids))
        if sync_projects:
            for existing_proj in target_user.assigned_projects.filter(company=company):
                if existing_proj.id not in [p.id for p in valid_projects]:
                    existing_proj.members.remove(target_user)
        for project in valid_projects:
            project.members.add(target_user)
            assigned_project_names.append(project.key)

    assigned_task_keys = []
    if task_ids is not None:
        valid_tasks = list(Task.objects.filter(company=company, id__in=task_ids))
        for task in valid_tasks:
            task.assignee = target_user
            task.save(update_fields=['assignee', 'updated_at'])
            assigned_task_keys.append(task.key)

    if new_tasks:
        for item in new_tasks:
            if not isinstance(item, dict):
                continue
            proj_id = item.get('project_id') or item.get('project')
            title = str(item.get('title', '')).strip()
            if not proj_id or not title:
                continue
            project = Project.objects.filter(company=company, id=proj_id).first()
            if not project:
                continue
            priority = item.get('priority', 'medium')
            if priority not in ('low', 'medium', 'high', 'urgent'):
                priority = 'medium'
            task_type = item.get('task_type', 'task')
            if task_type not in ('task', 'bug', 'feature', 'improvement'):
                task_type = 'task'
            task = Task.objects.create(
                company=company,
                project=project,
                title=title,
                description=str(item.get('description', '')).strip(),
                priority=priority,
                task_type=task_type,
                assignee=target_user,
                creator=actor,
            )
            project.members.add(target_user)
            assigned_task_keys.append(task.key)

    if assigned_project_names or assigned_task_keys:
        parts = []
        if assigned_project_names:
            parts.append(f"projects {', '.join(assigned_project_names)}")
        if assigned_task_keys:
            parts.append(f"tasks {', '.join(assigned_task_keys)}")
        log_activity(
            company=company,
            user=actor,
            action='UPDATE',
            resource_type='team',
            resource_id=target_user.id,
            description=f"Assigned {' and '.join(parts)} to {target_user.full_name}"
        )


class AuthRateThrottle(AnonRateThrottle):
    scope = 'auth'
    rate = '10/minute'


class PasswordResetRateThrottle(AnonRateThrottle):
    scope = 'password_reset'
    rate = '5/minute'


class CentriaTokenObtainPairView(TokenObtainPairView):
    serializer_class = CentriaTokenObtainPairSerializer
    throttle_classes = [AuthRateThrottle]

    def post(self, request, *args, **kwargs):
        res = super().post(request, *args, **kwargs)
        if res.status_code == 200:
            user = User.objects.filter(email=request.data.get('email', '').strip().lower()).first()
            if user:
                user.last_login = timezone.now()
                user.save(update_fields=['last_login'])
                log_activity(
                    company=user.company,
                    user=user,
                    action='LOGIN',
                    resource_type='auth',
                    description=f"User {user.email} logged in successfully."
                )
        return res


class RegisterView(views.APIView):
    permission_classes = [permissions.AllowAny]
    throttle_classes = [AuthRateThrottle]

    @transaction.atomic
    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        company_name = data['company_name'].strip()
        base_slug = slugify(company_name) or 'workspace'
        slug = base_slug
        counter = 1
        while Company.objects.filter(slug=slug).exists():
            slug = f"{base_slug}-{counter}"
            counter += 1

        company = Company.objects.create(
            name=company_name,
            slug=slug,
            plan='free'
        )

        roles = bootstrap_company_roles(company)
        owner_role = roles.get('Owner')

        email = data['email'].strip().lower()
        platform_admins = getattr(settings, 'PLATFORM_ADMIN_EMAILS', [])
        is_platform_admin = bool(platform_admins and email in platform_admins)

        user = User.objects.create_user(
            email=email,
            password=data['password'],
            full_name=data['full_name'].strip(),
            company=company,
            role=owner_role,
            is_platform_admin=is_platform_admin,
            is_staff=is_platform_admin,
        )

        log_activity(
            company=company,
            user=user,
            action='CREATE',
            resource_type='company',
            resource_id=company.id,
            description=f"Company '{company.name}' created by {user.email}"
        )

        refresh = RefreshToken.for_user(user)
        return Response({
            'message': 'Account created successfully',
            'access': str(refresh.access_token),
            'refresh': str(refresh),
            'user': UserSerializer(user).data,
            'company': CompanySerializer(company).data,
        }, status=status.HTTP_201_CREATED)


class ForgotPasswordView(views.APIView):
    permission_classes = [permissions.AllowAny]
    throttle_classes = [PasswordResetRateThrottle]

    def post(self, request):
        serializer = ForgotPasswordSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        email = serializer.validated_data['email'].strip().lower()

        user = User.objects.filter(email=email, is_active=True).first()
        if user:
            otp_code = ''.join(random.choices(string.digits, k=6))
            expires_at = timezone.now() + timedelta(minutes=10)

            PasswordResetOTP.objects.filter(user=user, is_used=False).update(is_used=True)
            PasswordResetOTP.objects.create(
                user=user,
                otp_code=otp_code,
                expires_at=expires_at,
            )

            send_otp_email(user.email, otp_code, user.full_name)
            log_activity(
                company=user.company,
                user=user,
                action='UPDATE',
                resource_type='auth',
                description=f"Password reset OTP sent to {user.email}"
            )

        return Response({
            'message': 'If an account matches that email, a verification code has been sent.'
        }, status=status.HTTP_200_OK)


class ResetPasswordView(views.APIView):
    permission_classes = [permissions.AllowAny]
    throttle_classes = [PasswordResetRateThrottle]

    def post(self, request):
        serializer = ResetPasswordSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        email = data['email'].strip().lower()
        otp_code = data['otp_code'].strip()
        new_password = data['new_password']

        user = User.objects.filter(email=email, is_active=True).first()
        if not user:
            return Response({'error': 'Invalid email or code.'}, status=status.HTTP_400_BAD_REQUEST)

        otp_record = PasswordResetOTP.objects.filter(
            user=user,
            otp_code=otp_code,
            is_used=False,
            expires_at__gte=timezone.now()
        ).first()

        if not otp_record:
            return Response({'error': 'Invalid or expired verification code.'}, status=status.HTTP_400_BAD_REQUEST)

        otp_record.is_used = True
        otp_record.save(update_fields=['is_used'])

        user.set_password(new_password)
        user.save(update_fields=['password'])

        log_activity(
            company=user.company,
            user=user,
            action='UPDATE',
            resource_type='auth',
            description=f"Password successfully reset for {user.email}"
        )

        return Response({'message': 'Password has been reset successfully. You can now sign in.'}, status=status.HTTP_200_OK)


class MeView(views.APIView):
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        user = User.objects.filter(id=request.user.id).select_related(
            'role', 'department', 'company'
        ).prefetch_related('assigned_projects', 'led_projects', 'assigned_tasks__project').first() or request.user
        return Response(UserSerializer(user).data)

    def put(self, request):
        allowed_fields = {k: v for k, v in request.data.items() if k in ('full_name', 'avatar_url')}
        serializer = UserSerializer(request.user, data=allowed_fields, partial=True)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(serializer.data)


class RoleListView(views.APIView):
    """Lists and creates roles within the active company."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        if not request.company:
            return Response([], status=status.HTTP_200_OK)
        roles = Role.objects.filter(company=request.company).order_by('name')
        if not roles.exists():
            bootstrap_company_roles(request.company)
            roles = Role.objects.filter(company=request.company).order_by('name')
        return Response(RoleSerializer(roles, many=True).data)

    def post(self, request):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can manage roles.'}, status=status.HTTP_403_FORBIDDEN)

        name = str(request.data.get('name', '')).strip()
        if not name:
            return Response({'error': 'Role name is required.'}, status=status.HTTP_400_BAD_REQUEST)
        if Role.objects.filter(company=request.company, name__iexact=name).exists():
            return Response({'error': 'A role with this name already exists.'}, status=status.HTTP_400_BAD_REQUEST)

        perms = request.data.get('permissions', ['projects.read', 'tasks.read', 'tasks.create', 'tasks.update'])
        if not isinstance(perms, list):
            perms = ['projects.read', 'tasks.read']

        role = Role.objects.create(
            company=request.company,
            name=name,
            description=str(request.data.get('description', '')).strip(),
            is_system=False,
            permissions=perms,
        )
        return Response(RoleSerializer(role).data, status=status.HTTP_201_CREATED)


class DepartmentListCreateView(views.APIView):
    """Lists company departments with members and allows creating new departments."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        if not request.company:
            return Response([], status=status.HTTP_200_OK)
        depts = Department.objects.filter(company=request.company).select_related(
            'head', 'head__role', 'head__department'
        ).prefetch_related(
            Prefetch('members', queryset=User.objects.filter(company=request.company).select_related('role', 'department'))
        ).annotate(
            annotated_member_count=Count('members', filter=Q(members__is_active=True), distinct=True),
            annotated_project_count=Count('projects', filter=Q(projects__is_archived=False), distinct=True),
        ).order_by('name')
        return Response(DepartmentSerializer(depts, many=True).data)

    @transaction.atomic
    def post(self, request):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can create departments.'}, status=status.HTTP_403_FORBIDDEN)

        name = str(request.data.get('name', '')).strip()
        if not name:
            return Response({'error': 'Department name is required.'}, status=status.HTTP_400_BAD_REQUEST)

        if Department.objects.filter(company=request.company, name__iexact=name).exists():
            return Response({'error': f"Department '{name}' already exists."}, status=status.HTTP_400_BAD_REQUEST)

        head_id = request.data.get('head_id') or request.data.get('head')
        head_user = None
        if head_id:
            head_user = User.objects.filter(company=request.company, id=head_id).first()
            if not head_user:
                return Response({'error': 'Department head must belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)

        dept = Department.objects.create(
            company=request.company,
            name=name,
            description=str(request.data.get('description', '')).strip(),
            head=head_user,
        )

        # Optional initial member IDs
        member_ids = request.data.get('member_ids') or []
        if isinstance(member_ids, list) and member_ids:
            User.objects.filter(company=request.company, id__in=member_ids).update(department=dept)
        if head_user and not head_user.department_id:
            head_user.department = dept
            head_user.save(update_fields=['department'])

        log_activity(
            company=request.company,
            user=request.user,
            action='CREATE',
            resource_type='department',
            resource_id=dept.id,
            description=f"Department '{dept.name}' created by {request.user.full_name}"
        )
        bump_company_dashboard_cache(request.company.id)

        dept = Department.objects.filter(id=dept.id).select_related('head').prefetch_related('members__role').first()
        return Response(DepartmentSerializer(dept).data, status=status.HTTP_201_CREATED)


class DepartmentDetailView(views.APIView):
    """Retrieve, update, or delete a department and view its members."""
    permission_classes = [permissions.IsAuthenticated]

    def _get_dept(self, request, pk):
        if not request.company:
            return None
        return Department.objects.filter(company=request.company, id=pk).select_related(
            'head', 'head__role'
        ).prefetch_related(
            Prefetch('members', queryset=User.objects.filter(company=request.company).select_related('role', 'department'))
        ).first()

    def get(self, request, pk):
        dept = self._get_dept(request, pk)
        if not dept:
            return Response({'error': 'Department not found.'}, status=status.HTTP_404_NOT_FOUND)
        return Response(DepartmentSerializer(dept).data)

    @transaction.atomic
    def patch(self, request, pk):
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can update departments.'}, status=status.HTTP_403_FORBIDDEN)
        dept = self._get_dept(request, pk)
        if not dept:
            return Response({'error': 'Department not found.'}, status=status.HTTP_404_NOT_FOUND)

        if 'name' in request.data:
            new_name = str(request.data.get('name', '')).strip()
            if not new_name:
                return Response({'error': 'Department name cannot be empty.'}, status=status.HTTP_400_BAD_REQUEST)
            if Department.objects.filter(company=request.company, name__iexact=new_name).exclude(id=dept.id).exists():
                return Response({'error': f"Department '{new_name}' already exists."}, status=status.HTTP_400_BAD_REQUEST)
            dept.name = new_name

        if 'description' in request.data:
            dept.description = str(request.data.get('description', '')).strip()

        if 'head_id' in request.data or 'head' in request.data:
            head_id = request.data.get('head_id') if 'head_id' in request.data else request.data.get('head')
            if head_id:
                head_user = User.objects.filter(company=request.company, id=head_id).first()
                if not head_user:
                    return Response({'error': 'Department head must belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)
                dept.head = head_user
            else:
                dept.head = None

        dept.save()

        log_activity(
            company=request.company,
            user=request.user,
            action='UPDATE',
            resource_type='department',
            resource_id=dept.id,
            description=f"Department '{dept.name}' updated by {request.user.full_name}"
        )
        bump_company_dashboard_cache(request.company.id)

        dept = self._get_dept(request, pk)
        return Response(DepartmentSerializer(dept).data)

    def put(self, request, pk):
        return self.patch(request, pk)

    def delete(self, request, pk):
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can delete departments.'}, status=status.HTTP_403_FORBIDDEN)
        dept = self._get_dept(request, pk)
        if not dept:
            return Response({'error': 'Department not found.'}, status=status.HTTP_404_NOT_FOUND)

        dept_name = dept.name
        dept_id = dept.id
        User.objects.filter(company=request.company, department=dept).update(department=None)
        dept.delete()

        log_activity(
            company=request.company,
            user=request.user,
            action='DELETE',
            resource_type='department',
            resource_id=dept_id,
            description=f"Department '{dept_name}' deleted by {request.user.full_name}"
        )
        bump_company_dashboard_cache(request.company.id)
        return Response(status=status.HTTP_204_NO_CONTENT)


class DepartmentMembersView(views.APIView):
    """Add or remove members in a department."""
    permission_classes = [permissions.IsAuthenticated]

    def post(self, request, pk):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can manage department members.'}, status=status.HTTP_403_FORBIDDEN)

        dept = Department.objects.filter(company=request.company, id=pk).first()
        if not dept:
            return Response({'error': 'Department not found.'}, status=status.HTTP_404_NOT_FOUND)

        user_ids = request.data.get('user_ids')
        if user_ids is None and request.data.get('user_id'):
            user_ids = [request.data.get('user_id')]
        if not isinstance(user_ids, list) or not user_ids:
            return Response({'error': 'Provide at least one user_id to add.'}, status=status.HTTP_400_BAD_REQUEST)

        users = list(User.objects.filter(company=request.company, id__in=user_ids))
        if not users:
            return Response({'error': 'No matching users found in your company.'}, status=status.HTTP_404_NOT_FOUND)

        User.objects.filter(id__in=[u.id for u in users]).update(department=dept)
        names = ', '.join(u.full_name for u in users)
        log_activity(
            company=request.company,
            user=request.user,
            action='UPDATE',
            resource_type='department',
            resource_id=dept.id,
            description=f"Added {names} to department '{dept.name}'"
        )
        bump_company_dashboard_cache(request.company.id)

        dept = Department.objects.filter(id=dept.id).select_related('head').prefetch_related(
            Prefetch('members', queryset=User.objects.filter(company=request.company).select_related('role', 'department'))
        ).first()
        return Response(DepartmentSerializer(dept).data)

    def delete(self, request, pk, user_id=None):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can manage department members.'}, status=status.HTTP_403_FORBIDDEN)

        dept = Department.objects.filter(company=request.company, id=pk).first()
        if not dept:
            return Response({'error': 'Department not found.'}, status=status.HTTP_404_NOT_FOUND)

        target_id = user_id or request.data.get('user_id')
        member = User.objects.filter(company=request.company, id=target_id, department=dept).first()
        if not member:
            return Response({'error': 'Member not found in this department.'}, status=status.HTTP_404_NOT_FOUND)

        member.department = None
        member.save(update_fields=['department'])
        if dept.head_id == member.id:
            dept.head = None
            dept.save(update_fields=['head'])

        log_activity(
            company=request.company,
            user=request.user,
            action='UPDATE',
            resource_type='department',
            resource_id=dept.id,
            description=f"Removed {member.full_name} from department '{dept.name}'"
        )
        bump_company_dashboard_cache(request.company.id)

        dept = Department.objects.filter(id=dept.id).select_related('head').prefetch_related(
            Prefetch('members', queryset=User.objects.filter(company=request.company).select_related('role', 'department'))
        ).first()
        return Response(DepartmentSerializer(dept).data)


class TeamListView(views.APIView):
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        if not request.company:
            return Response([], status=status.HTTP_200_OK)
        include_inactive = request.query_params.get('include_inactive') in ('1', 'true')
        qs = _team_queryset(request.company)
        if not include_inactive:
            qs = qs.filter(is_active=True)

        department_id = request.query_params.get('department')
        if department_id:
            qs = qs.filter(department_id=department_id)

        role_id = request.query_params.get('role')
        if role_id:
            qs = qs.filter(role_id=role_id)

        return Response(UserSerializer(qs, many=True).data)

    @transaction.atomic
    def post(self, request):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can add company users.'}, status=status.HTTP_403_FORBIDDEN)

        email = str(request.data.get('email', '')).strip().lower()
        full_name = str(request.data.get('full_name', '')).strip()
        if not email or '@' not in email:
            return Response({'error': 'A valid work email is required.'}, status=status.HTTP_400_BAD_REQUEST)
        if not full_name:
            return Response({'error': 'Full name is required.'}, status=status.HTTP_400_BAD_REQUEST)
        if User.objects.filter(email=email).exists():
            return Response({'error': 'A user with this email already exists.'}, status=status.HTTP_400_BAD_REQUEST)

        # Ensure company roles exist
        if not Role.objects.filter(company=request.company).exists():
            bootstrap_company_roles(request.company)

        role_id = request.data.get('role_id') or request.data.get('role')
        if not role_id:
            return Response({'error': 'Role allocation is required when creating a user.'}, status=status.HTTP_400_BAD_REQUEST)
        role = Role.objects.filter(company=request.company, id=role_id).first()
        if not role:
            return Response({'error': 'Selected role does not belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)

        department_id = request.data.get('department_id') or request.data.get('department')
        if not department_id:
            return Response({'error': 'Department allocation is required when creating a user.'}, status=status.HTTP_400_BAD_REQUEST)
        department = Department.objects.filter(company=request.company, id=department_id).first()
        if not department:
            return Response({'error': 'Selected department does not belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)

        raw_password = request.data.get('password')
        generated_password = None
        if raw_password is not None and str(raw_password).strip():
            password = str(raw_password)
            if len(password) < 8:
                return Response({'error': 'Password must be at least 8 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
            try:
                validate_password(password)
            except DjangoValidationError as exc:
                return Response({'error': ' '.join(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)
        else:
            generated_password = ''.join(random.choices(string.ascii_letters + string.digits, k=12))
            password = generated_password

        user = User.objects.create_user(
            email=email,
            password=password,
            full_name=full_name,
            company=request.company,
            role=role,
            department=department,
            is_active=True,
        )

        project_ids = request.data.get('project_ids')
        task_ids = request.data.get('task_ids')
        new_tasks = request.data.get('new_tasks')

        log_activity(
            company=request.company,
            user=request.user,
            action='CREATE',
            resource_type='team',
            resource_id=user.id,
            description=f"Added {user.full_name} ({user.email}) as {role.name} in {department.name}"
        )

        _assign_projects_and_tasks(
            company=request.company,
            actor=request.user,
            target_user=user,
            project_ids=project_ids,
            task_ids=task_ids,
            new_tasks=new_tasks,
            sync_projects=False,
        )
        bump_company_dashboard_cache(request.company.id)

        refreshed = _team_queryset(request.company).filter(id=user.id).first() or user
        payload = {
            'message': f"User {user.email} added to {department.name} as {role.name}.",
            'user': UserSerializer(refreshed).data,
        }
        if generated_password:
            payload['temporary_password'] = generated_password
        return Response(payload, status=status.HTTP_201_CREATED)


class TeamMemberDetailView(views.APIView):
    """Update a company user's role, department, status, password, or assignments."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request, pk):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        user = _team_queryset(request.company).filter(id=pk).first()
        if not user:
            return Response({'error': 'User not found.'}, status=status.HTTP_404_NOT_FOUND)
        return Response(UserSerializer(user).data)

    @transaction.atomic
    def patch(self, request, pk):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can update company users.'}, status=status.HTTP_403_FORBIDDEN)

        target_user = User.objects.filter(company=request.company, id=pk).first()
        if not target_user:
            return Response({'error': 'User not found.'}, status=status.HTTP_404_NOT_FOUND)

        if 'full_name' in request.data:
            full_name = str(request.data.get('full_name', '')).strip()
            if not full_name:
                return Response({'error': 'Full name cannot be empty.'}, status=status.HTTP_400_BAD_REQUEST)
            target_user.full_name = full_name

        if 'role_id' in request.data or 'role' in request.data:
            role_id = request.data.get('role_id') if 'role_id' in request.data else request.data.get('role')
            role = Role.objects.filter(company=request.company, id=role_id).first() if role_id else None
            if not role:
                return Response({'error': 'Selected role does not belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)
            target_user.role = role

        if 'department_id' in request.data or 'department' in request.data:
            dept_id = request.data.get('department_id') if 'department_id' in request.data else request.data.get('department')
            if dept_id:
                dept = Department.objects.filter(company=request.company, id=dept_id).first()
                if not dept:
                    return Response({'error': 'Selected department does not belong to your company.'}, status=status.HTTP_400_BAD_REQUEST)
                target_user.department = dept
            else:
                target_user.department = None

        if 'is_active' in request.data:
            is_active = bool(request.data.get('is_active'))
            if target_user.id == request.user.id and not is_active:
                return Response({'error': 'You cannot deactivate your own account.'}, status=status.HTTP_400_BAD_REQUEST)
            target_user.is_active = is_active

        if 'password' in request.data and str(request.data.get('password', '')).strip():
            new_pwd = str(request.data.get('password'))
            if len(new_pwd) < 8:
                return Response({'error': 'Password must be at least 8 characters long.'}, status=status.HTTP_400_BAD_REQUEST)
            try:
                validate_password(new_pwd, user=target_user)
            except DjangoValidationError as exc:
                return Response({'error': ' '.join(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)
            target_user.set_password(new_pwd)

        target_user.save()

        project_ids = request.data.get('project_ids')
        task_ids = request.data.get('task_ids')
        new_tasks = request.data.get('new_tasks')
        _assign_projects_and_tasks(
            company=request.company,
            actor=request.user,
            target_user=target_user,
            project_ids=project_ids,
            task_ids=task_ids,
            new_tasks=new_tasks,
            sync_projects=(project_ids is not None),
        )

        log_activity(
            company=request.company,
            user=request.user,
            action='UPDATE',
            resource_type='team',
            resource_id=target_user.id,
            description=f"Updated user {target_user.full_name} ({target_user.email})"
        )
        bump_company_dashboard_cache(request.company.id)

        refreshed = _team_queryset(request.company).filter(id=target_user.id).first() or target_user
        return Response(UserSerializer(refreshed).data)

    def put(self, request, pk):
        return self.patch(request, pk)

    def delete(self, request, pk):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can remove company users.'}, status=status.HTTP_403_FORBIDDEN)

        target_user = User.objects.filter(company=request.company, id=pk).first()
        if not target_user:
            return Response({'error': 'User not found.'}, status=status.HTTP_404_NOT_FOUND)
        if target_user.id == request.user.id:
            return Response({'error': 'You cannot remove your own account.'}, status=status.HTTP_400_BAD_REQUEST)

        target_user.is_active = False
        target_user.save(update_fields=['is_active'])
        log_activity(
            company=request.company,
            user=request.user,
            action='DELETE',
            resource_type='team',
            resource_id=target_user.id,
            description=f"Deactivated user {target_user.full_name} ({target_user.email})"
        )
        bump_company_dashboard_cache(request.company.id)
        return Response(status=status.HTTP_204_NO_CONTENT)


class TeamMemberAssignView(views.APIView):
    """Assign projects and/or tasks directly to a company user."""
    permission_classes = [permissions.IsAuthenticated]

    @transaction.atomic
    def post(self, request, pk):
        if not request.company:
            return Response({'error': 'No company workspace active'}, status=status.HTTP_400_BAD_REQUEST)
        if not can_manage_team(request.user):
            return Response({'error': 'Only company owners or admins can assign work to users.'}, status=status.HTTP_403_FORBIDDEN)

        target_user = User.objects.filter(company=request.company, id=pk, is_active=True).first()
        if not target_user:
            return Response({'error': 'Active user not found in your company.'}, status=status.HTTP_404_NOT_FOUND)

        project_ids = request.data.get('project_ids')
        task_ids = request.data.get('task_ids')
        new_tasks = request.data.get('new_tasks')
        if request.data.get('new_task') and not new_tasks:
            new_tasks = [request.data.get('new_task')]
        sync_projects = bool(request.data.get('sync_projects', project_ids is not None))

        _assign_projects_and_tasks(
            company=request.company,
            actor=request.user,
            target_user=target_user,
            project_ids=project_ids,
            task_ids=task_ids,
            new_tasks=new_tasks,
            sync_projects=sync_projects,
        )
        bump_company_dashboard_cache(request.company.id)

        refreshed = _team_queryset(request.company).filter(id=target_user.id).first() or target_user
        return Response(UserSerializer(refreshed).data)


class PlatformAdminOverviewView(views.APIView):
    """Platform administrator overview dashboard for authorized platform administrators."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        if not (request.user.is_platform_admin or request.user.is_superuser):
            return Response({'error': 'Platform administrator access required.'}, status=status.HTTP_403_FORBIDDEN)

        companies_count = Company.objects.count()
        users_count = User.objects.count()
        active_companies = Company.objects.filter(is_active=True).count()
        recent_companies = CompanySerializer(Company.objects.order_by('-created_at')[:10], many=True).data

        return Response({
            'total_companies': companies_count,
            'active_companies': active_companies,
            'total_users': users_count,
            'recent_companies': recent_companies,
        })


class RealtimeConfigView(views.APIView):
    """Exposes real-time connectivity endpoints and Neon Realtime credentials for authenticated clients."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        from core.realtime import get_neon_realtime_config
        config = get_neon_realtime_config()
        config['company_id'] = str(request.company.id) if request.company else None
        config['ws_workspace_url'] = f"/ws/workspace/{request.company.id}/" if request.company else None
        config['ws_ai_stream_url'] = "/ws/ai/stream/"
        if not (getattr(request.user, 'is_platform_admin', False) or getattr(request.user, 'is_superuser', False)):
            config.pop('realtime_token', None)
        return Response(config)
