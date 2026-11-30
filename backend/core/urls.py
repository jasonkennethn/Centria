from django.urls import path
from rest_framework_simplejwt.views import TokenRefreshView
from core.views import (
    CentriaTokenObtainPairView,
    RegisterView,
    ForgotPasswordView,
    ResetPasswordView,
    MeView,
    RoleListView,
    DepartmentListCreateView,
    DepartmentDetailView,
    DepartmentMembersView,
    TeamListView,
    TeamMemberDetailView,
    TeamMemberAssignView,
    PlatformAdminOverviewView,
    RealtimeConfigView,
)

urlpatterns = [
    path('register/', RegisterView.as_view(), name='register'),
    path('login/', CentriaTokenObtainPairView.as_view(), name='login'),
    path('token/refresh/', TokenRefreshView.as_view(), name='token_refresh'),
    path('forgot-password/', ForgotPasswordView.as_view(), name='forgot_password'),
    path('reset-password/', ResetPasswordView.as_view(), name='reset_password'),
    path('me/', MeView.as_view(), name='me'),
    path('roles/', RoleListView.as_view(), name='role_list'),
    path('departments/', DepartmentListCreateView.as_view(), name='department_list'),
    path('departments/<uuid:pk>/', DepartmentDetailView.as_view(), name='department_detail'),
    path('departments/<uuid:pk>/members/', DepartmentMembersView.as_view(), name='department_members'),
    path('departments/<uuid:pk>/members/<uuid:user_id>/', DepartmentMembersView.as_view(), name='department_member_remove'),
    path('team/', TeamListView.as_view(), name='team_list'),
    path('team/<uuid:pk>/', TeamMemberDetailView.as_view(), name='team_member_detail'),
    path('team/<uuid:pk>/assign/', TeamMemberAssignView.as_view(), name='team_member_assign'),
    path('platform-admin/', PlatformAdminOverviewView.as_view(), name='platform_admin_overview'),
    path('realtime/config/', RealtimeConfigView.as_view(), name='realtime_config'),
]
