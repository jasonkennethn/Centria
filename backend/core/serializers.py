from rest_framework import serializers
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer
from django.contrib.auth.password_validation import validate_password
from core.models import Company, User, Role, Department, PasswordResetOTP


class RoleSerializer(serializers.ModelSerializer):
    class Meta:
        model = Role
        fields = ['id', 'name', 'description', 'is_system', 'permissions']


class CompanySerializer(serializers.ModelSerializer):
    class Meta:
        model = Company
        fields = ['id', 'name', 'slug', 'domain', 'logo_url', 'plan', 'is_active', 'created_at']
        read_only_fields = ['id', 'created_at']


class DepartmentSummarySerializer(serializers.ModelSerializer):
    class Meta:
        model = Department
        fields = ['id', 'name', 'description']


class LightweightUserSerializer(serializers.ModelSerializer):
    role_name = serializers.CharField(source='role.name', read_only=True, default='Member')
    department_name = serializers.CharField(source='department.name', read_only=True, default=None)

    class Meta:
        model = User
        fields = [
            'id', 'email', 'full_name', 'avatar_url',
            'role', 'role_name', 'department', 'department_name', 'is_active'
        ]


class DepartmentSerializer(serializers.ModelSerializer):
    head_details = LightweightUserSerializer(source='head', read_only=True)
    member_count = serializers.SerializerMethodField()
    project_count = serializers.SerializerMethodField()
    members = serializers.SerializerMethodField()

    class Meta:
        model = Department
        fields = [
            'id', 'company', 'name', 'description',
            'head', 'head_details', 'member_count', 'project_count',
            'members', 'created_at', 'updated_at'
        ]
        read_only_fields = ['id', 'company', 'created_at', 'updated_at']

    def get_member_count(self, obj):
        if hasattr(obj, 'annotated_member_count'):
            return obj.annotated_member_count
        return obj.members.filter(is_active=True).count()

    def get_project_count(self, obj):
        if hasattr(obj, 'annotated_project_count'):
            return obj.annotated_project_count
        return obj.projects.filter(is_archived=False).count()

    def get_members(self, obj):
        members_qs = obj.members.all()
        return LightweightUserSerializer(members_qs, many=True).data


class UserSerializer(serializers.ModelSerializer):
    role_details = RoleSerializer(source='role', read_only=True)
    company_details = CompanySerializer(source='company', read_only=True)
    department_details = DepartmentSummarySerializer(source='department', read_only=True)
    assigned_projects = serializers.SerializerMethodField()
    assigned_tasks = serializers.SerializerMethodField()
    assigned_tasks_count = serializers.SerializerMethodField()
    open_tasks_count = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = [
            'id', 'email', 'full_name', 'avatar_url', 'company', 'company_details',
            'role', 'role_details', 'department', 'department_details',
            'assigned_projects', 'assigned_tasks', 'assigned_tasks_count', 'open_tasks_count',
            'is_platform_admin', 'is_staff', 'is_active', 'date_joined', 'last_login'
        ]
        read_only_fields = ['id', 'is_platform_admin', 'is_staff', 'date_joined', 'last_login']

    def get_assigned_projects(self, obj):
        seen = {}
        for p in obj.assigned_projects.all():
            seen[str(p.id)] = {
                'id': str(p.id),
                'key': p.key,
                'name': p.name,
                'status': p.status,
                'is_lead': p.lead_id == obj.id,
            }
        for p in obj.led_projects.all():
            pid = str(p.id)
            if pid not in seen:
                seen[pid] = {
                    'id': pid,
                    'key': p.key,
                    'name': p.name,
                    'status': p.status,
                    'is_lead': True,
                }
            else:
                seen[pid]['is_lead'] = True
        return list(seen.values())

    def get_assigned_tasks(self, obj):
        tasks = list(obj.assigned_tasks.all())[:20]
        return [
            {
                'id': str(t.id),
                'key': t.key,
                'title': t.title,
                'status': t.status,
                'priority': t.priority,
                'project': str(t.project_id),
            }
            for t in tasks
        ]

    def get_assigned_tasks_count(self, obj):
        return obj.assigned_tasks.count()

    def get_open_tasks_count(self, obj):
        return sum(1 for t in obj.assigned_tasks.all() if t.status != 'done')


class CentriaTokenObtainPairSerializer(TokenObtainPairSerializer):
    """Enriches JWT with user profile, role, department, and company context."""
    def validate(self, attrs):
        if 'email' in attrs and isinstance(attrs['email'], str):
            attrs['email'] = attrs['email'].strip().lower()
        data = super().validate(attrs)
        user = self.user
        data['user'] = {
            'id': str(user.id),
            'email': user.email,
            'full_name': user.full_name,
            'avatar_url': user.avatar_url,
            'is_platform_admin': user.is_platform_admin,
            'company': {
                'id': str(user.company.id) if user.company else None,
                'name': user.company.name if user.company else None,
                'slug': user.company.slug if user.company else None,
                'plan': user.company.plan if user.company else 'free',
            } if user.company else None,
            'role': {
                'id': str(user.role.id) if user.role else None,
                'name': user.role.name if user.role else 'Member',
                'permissions': user.role.permissions if user.role else [],
            } if user.role else None,
            'department': {
                'id': str(user.department.id),
                'name': user.department.name,
            } if user.department else None,
        }
        return data


class RegisterSerializer(serializers.Serializer):
    company_name = serializers.CharField(max_length=255)
    full_name = serializers.CharField(max_length=255)
    email = serializers.EmailField()
    password = serializers.CharField(write_only=True, min_length=8)

    def validate_email(self, value):
        norm = value.strip().lower()
        if User.objects.filter(email=norm).exists():
            raise serializers.ValidationError("An account with this email already exists.")
        return norm


class ForgotPasswordSerializer(serializers.Serializer):
    email = serializers.EmailField()


class ResetPasswordSerializer(serializers.Serializer):
    email = serializers.EmailField()
    otp_code = serializers.CharField(max_length=6, min_length=6)
    new_password = serializers.CharField(write_only=True, min_length=8)

    def validate_new_password(self, value):
        validate_password(value)
        return value
