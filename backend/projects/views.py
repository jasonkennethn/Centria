from rest_framework import viewsets, permissions, views, status, exceptions
from rest_framework.response import Response
from rest_framework.decorators import action
from django.core.cache import cache
from django.db.models import Count, Q, Prefetch
from core.models import User, Department
from core.views import bump_company_dashboard_cache
from projects.models import Project, Task, TaskComment, Customer
from projects.serializers import (
    ProjectSerializer,
    TaskSerializer,
    TaskCommentSerializer,
    CustomerSerializer,
)
from approvals.models import ApprovalRequest
from audit.models import log_activity, AuditLog


class ProjectViewSet(viewsets.ModelViewSet):
    serializer_class = ProjectSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        if not self.request.company:
            return Project.objects.none()
        qs = Project.objects.filter(company=self.request.company).annotate(
            task_count=Count('tasks', distinct=True),
            open_task_count=Count('tasks', filter=~Q(tasks__status='done'), distinct=True)
        ).select_related('lead', 'lead__role', 'lead__department', 'department').prefetch_related(
            Prefetch('members', queryset=User.objects.filter(company=self.request.company).select_related('role', 'department'))
        )

        department_id = self.request.query_params.get('department')
        if department_id:
            qs = qs.filter(department_id=department_id)

        member_filter = self.request.query_params.get('member')
        if member_filter:
            if member_filter == 'me':
                qs = qs.filter(Q(members=self.request.user) | Q(lead=self.request.user)).distinct()
            else:
                qs = qs.filter(Q(members__id=member_filter) | Q(lead_id=member_filter)).distinct()

        return qs

    def _validate_relations(self, serializer):
        lead = serializer.validated_data.get('lead')
        if lead and lead.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Selected lead must belong to your company.")

        department = serializer.validated_data.get('department')
        if department and department.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Selected department must belong to your company.")

        members = serializer.validated_data.get('members')
        if members is not None:
            for member in members:
                if member.company_id != self.request.company.id:
                    raise exceptions.PermissionDenied("All project members must belong to your company.")

    def perform_create(self, serializer):
        self._validate_relations(serializer)
        project = serializer.save(company=self.request.company)
        if project.lead and not project.members.filter(id=project.lead_id).exists():
            project.members.add(project.lead)
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='CREATE',
            resource_type='project',
            resource_id=project.id,
            description=f"Project '{project.name}' created by {self.request.user.email}"
        )
        bump_company_dashboard_cache(self.request.company.id)

    def perform_update(self, serializer):
        self._validate_relations(serializer)
        project = serializer.save()
        if project.lead and not project.members.filter(id=project.lead_id).exists():
            project.members.add(project.lead)
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='UPDATE',
            resource_type='project',
            resource_id=project.id,
            description=f"Project '{project.name}' updated by {self.request.user.email}"
        )
        bump_company_dashboard_cache(self.request.company.id)

    def perform_destroy(self, instance):
        project_id = instance.id
        project_name = instance.name
        instance.delete()
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='DELETE',
            resource_type='project',
            resource_id=project_id,
            description=f"Project '{project_name}' deleted by {self.request.user.email}"
        )
        bump_company_dashboard_cache(self.request.company.id)


class TaskViewSet(viewsets.ModelViewSet):
    serializer_class = TaskSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        if not self.request.company:
            return Task.objects.none()
        qs = Task.objects.filter(company=self.request.company).select_related(
            'project', 'assignee', 'assignee__role', 'assignee__department',
            'creator', 'creator__role', 'creator__department'
        ).prefetch_related('comments__author')

        project_id = self.request.query_params.get('project')
        if project_id:
            qs = qs.filter(project_id=project_id)

        status_filter = self.request.query_params.get('status')
        if status_filter:
            qs = qs.filter(status=status_filter)

        assignee_filter = self.request.query_params.get('assignee')
        if assignee_filter:
            if assignee_filter == 'me':
                qs = qs.filter(assignee=self.request.user)
            else:
                qs = qs.filter(assignee_id=assignee_filter)

        return qs

    def perform_create(self, serializer):
        project = serializer.validated_data.get('project')
        if project and project.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Project does not belong to your company.")

        assignee = serializer.validated_data.get('assignee')
        if assignee and assignee.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Assignee does not belong to your company.")

        task = serializer.save(company=self.request.company, creator=self.request.user)
        if assignee and project and not project.members.filter(id=assignee.id).exists():
            project.members.add(assignee)
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='CREATE',
            resource_type='task',
            resource_id=task.id,
            description=f"Task '{task.key}: {task.title}' created."
        )
        bump_company_dashboard_cache(self.request.company.id)

    def perform_update(self, serializer):
        project = serializer.validated_data.get('project')
        if project and project.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Project does not belong to your company.")

        assignee = serializer.validated_data.get('assignee')
        if assignee and assignee.company_id != self.request.company.id:
            raise exceptions.PermissionDenied("Assignee does not belong to your company.")

        old_obj = self.get_object()
        old_status = old_obj.status
        old_assignee_id = old_obj.assignee_id
        task = serializer.save()

        if task.assignee and task.project and not task.project.members.filter(id=task.assignee_id).exists():
            task.project.members.add(task.assignee)

        if old_status != task.status:
            log_activity(
                company=self.request.company,
                user=self.request.user,
                action='UPDATE',
                resource_type='task',
                resource_id=task.id,
                description=f"Task '{task.key}' status updated from {old_status} to {task.status}"
            )
        elif old_assignee_id != task.assignee_id:
            assignee_label = task.assignee.full_name if task.assignee else 'Unassigned'
            log_activity(
                company=self.request.company,
                user=self.request.user,
                action='UPDATE',
                resource_type='task',
                resource_id=task.id,
                description=f"Task '{task.key}' assigned to {assignee_label}"
            )
        bump_company_dashboard_cache(self.request.company.id)

    def perform_destroy(self, instance):
        task_id = instance.id
        task_key = instance.key
        instance.delete()
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='DELETE',
            resource_type='task',
            resource_id=task_id,
            description=f"Task '{task_key}' deleted."
        )
        bump_company_dashboard_cache(self.request.company.id)

    @action(detail=True, methods=['post'], url_path='comments')
    def add_comment(self, request, pk=None):
        task = self.get_object()
        if task.company_id != request.company.id:
            return Response({'error': 'Permission denied.'}, status=status.HTTP_403_FORBIDDEN)
        content = request.data.get('content', '').strip()
        if not content:
            return Response({'error': 'Comment content cannot be empty'}, status=status.HTTP_400_BAD_REQUEST)
        comment = TaskComment.objects.create(
            task=task,
            author=request.user,
            content=content
        )
        return Response(TaskCommentSerializer(comment).data, status=status.HTTP_201_CREATED)


class CustomerViewSet(viewsets.ModelViewSet):
    serializer_class = CustomerSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        if not self.request.company:
            return Customer.objects.none()
        return Customer.objects.filter(company=self.request.company)

    def perform_create(self, serializer):
        customer = serializer.save(company=self.request.company)
        log_activity(
            company=self.request.company,
            user=self.request.user,
            action='CREATE',
            resource_type='customer',
            resource_id=customer.id,
            description=f"Customer '{customer.name}' added."
        )


class DashboardMyDayView(views.APIView):
    """Aggregates workspace metrics, next steps, and pending approvals for My Day dashboard."""
    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        company = request.company
        user = request.user
        if not company:
            return Response({'error': 'No company active'}, status=status.HTTP_400_BAD_REQUEST)

        ver = cache.get(f"dash_ver_{company.id}", 1)
        cache_key = f"dash_my_day_{company.id}_{user.id}_v{ver}"
        cached_payload = cache.get(cache_key)
        if cached_payload is not None:
            return Response(cached_payload)

        task_stats = Task.objects.filter(company=company).aggregate(
            open_count=Count('id', filter=~Q(status='done')),
            urgent_count=Count('id', filter=Q(priority__in=['high', 'urgent']) & ~Q(status='done')),
        )
        total_open_tasks = task_stats['open_count'] or 0
        urgent_tasks_count = task_stats['urgent_count'] or 0

        active_projects_count = Project.objects.filter(company=company, status='active').count()
        pending_approvals_count = ApprovalRequest.objects.filter(company=company, status='pending').count()
        team_members_count = User.objects.filter(company=company, is_active=True).count()
        departments_count = Department.objects.filter(company=company).count()

        my_tasks = Task.objects.filter(
            company=company,
            assignee=user
        ).exclude(status='done').select_related(
            'project', 'assignee', 'assignee__role', 'assignee__department',
            'creator', 'creator__role', 'creator__department'
        ).prefetch_related(
            'comments__author'
        ).order_by('due_date', '-created_at')[:5]

        recent_logs = AuditLog.objects.filter(company=company).select_related('user').order_by('-timestamp')[:8]
        activity_items = [{
            'id': str(log.id),
            'action': log.action,
            'description': log.description,
            'user': log.user.full_name if log.user else 'System',
            'timestamp': log.timestamp.isoformat(),
        } for log in recent_logs]

        payload = {
            'workspace_name': company.name,
            'user_name': user.full_name,
            'metrics': {
                'active_projects': active_projects_count,
                'open_issues': total_open_tasks,
                'urgent_issues': urgent_tasks_count,
                'pending_reviews': pending_approvals_count,
                'team_members': team_members_count,
                'departments': departments_count,
            },
            'next_steps': TaskSerializer(my_tasks, many=True).data,
            'recent_activity': activity_items,
        }

        cache.set(cache_key, payload, timeout=10)
        return Response(payload)
