import { Routes, Route, Navigate } from 'react-router-dom'
import SystemSettingsPage from './pages/SystemSettingsPage.jsx'
import FeatureFlagsPage from './pages/FeatureFlagsPage.jsx'
import PlannerMenuAvailabilityPage from './pages/PlannerMenuAvailabilityPage.jsx'
import MenuPlacementsPage from './pages/MenuPlacementsPage.jsx'
import MenuPlacementFormPage from './pages/MenuPlacementFormPage.jsx'
import MenuSectionsPage from './pages/MenuSectionsPage.jsx'
import MenuSectionFormPage from './pages/MenuSectionFormPage.jsx'
import RegisterCustomFieldLimitsPage from './pages/RegisterCustomFieldLimitsPage.jsx'
import ModulesPage from './pages/ModulesPage.jsx'
import ModuleDetailPage from './pages/ModuleDetailPage.jsx'
import EarlyWarningDefaultsPage from './pages/EarlyWarningDefaultsPage.jsx'
import EarlyWarningSignalEditPage from './pages/EarlyWarningSignalEditPage.jsx'
import LessonsToRisksDefaultsPage from './pages/LessonsToRisksDefaultsPage.jsx'
import BenefitsAfterClosureDefaultsPage from './pages/BenefitsAfterClosureDefaultsPage.jsx'
import FieldCaptureDefaultsPage from './pages/FieldCaptureDefaultsPage.jsx'
import MessagingApprovalsPage from './pages/MessagingApprovalsPage.jsx'
import PortalDefaultsPage from './pages/PortalDefaultsPage.jsx'
import DonorReportingDefaultsPage from './pages/DonorReportingDefaultsPage.jsx'
import TrainingTeamsPage from './pages/TrainingTeamsPage.jsx'
import AccountingExportPage from './pages/AccountingExportPage.jsx'
import TrackerSyncPage from './pages/TrackerSyncPage.jsx'
import BackgroundJobsPage from './pages/BackgroundJobsPage.jsx'
import BackgroundJobDetailPage from './pages/BackgroundJobDetailPage.jsx'
import BackgroundJobHousekeepingPage from './pages/BackgroundJobHousekeepingPage.jsx'
import BackgroundJobHousekeepingEditPage from './pages/BackgroundJobHousekeepingEditPage.jsx'
import ApiUsagePage from './pages/ApiUsagePage.jsx'
import MaintenanceModePage from './pages/MaintenanceModePage.jsx'
import SystemHealthPage from './pages/SystemHealthPage.jsx'
import CurrencyListPage from './pages/CurrencyListPage.jsx'
import ExchangeRateListPage from './pages/ExchangeRateListPage.jsx'
import CountryListPage from './pages/CountryListPage.jsx'
import IDGenerationRulesPage from './pages/IDGenerationRulesPage.jsx'
import IDGenerationRuleFormPage from './pages/IDGenerationRuleFormPage.jsx'
import GeneratedIDsPage from './pages/GeneratedIDsPage.jsx'
import IdToApplicationReportPage from './pages/IdToApplicationReportPage.jsx'
import NotificationTemplatesPage from './pages/NotificationTemplatesPage.jsx'
import NotificationTemplateFormPage from './pages/NotificationTemplateFormPage.jsx'
import AlertRulesPage from './pages/AlertRulesPage.jsx'
import AlertRuleFormPage from './pages/AlertRuleFormPage.jsx'
import TestDashboardPage from './pages/TestDashboardPage.jsx'
import TestSuiteDetailPage from './pages/TestSuiteDetailPage.jsx'
import TestRunDetailPage from './pages/TestRunDetailPage.jsx'
import TestResultDetailPage from './pages/TestResultDetailPage.jsx'
import TestFixPatternsPage from './pages/TestFixPatternsPage.jsx'
import EmailProviderConfigPage from './pages/EmailProviderConfigPage.jsx'
import ProfessionalRolesPage from './pages/ProfessionalRolesPage.jsx'
import ProfessionalRoleFormPage from './pages/ProfessionalRoleFormPage.jsx'
import IndustryCategoriesPage from './pages/IndustryCategoriesPage.jsx'
import IndustryCategoryFormPage from './pages/IndustryCategoryFormPage.jsx'
import IndustrySegmentsPage from './pages/IndustrySegmentsPage.jsx'
import IndustrySegmentFormPage from './pages/IndustrySegmentFormPage.jsx'
import IndustryPacksPage from './pages/IndustryPacksPage.jsx'
import IndustryPackFormPage from './pages/IndustryPackFormPage.jsx'

export default function SystemRoutes() {
  return (
    <Routes>
      <Route path="system-settings" element={<SystemSettingsPage />} />
      <Route path="feature-flags" element={<FeatureFlagsPage />} />
      <Route path="planner-menu" element={<PlannerMenuAvailabilityPage />} />
      {/* v217 (monorepo v1341): consolidated role menu placements */}
      <Route path="menu-placements" element={<MenuPlacementsPage />} />
      <Route path="menu-placement-form" element={<MenuPlacementFormPage />} />
      <Route path="menu-sections" element={<MenuSectionsPage />} />
      <Route path="menu-section-form" element={<MenuSectionFormPage />} />
      <Route path="register-custom-fields" element={<RegisterCustomFieldLimitsPage />} />
      {/* v280 (monorepo v1363): add-on modules */}
      <Route path="modules" element={<ModulesPage />} />
      <Route path="modules/:code" element={<ModuleDetailPage />} />
      <Route path="early-warning" element={<EarlyWarningDefaultsPage />} />
      <Route path="early-warning/:code" element={<EarlyWarningSignalEditPage />} />
      {/* v284 (monorepo v1367): lessons to risks defaults */}
      <Route path="lessons-to-risks" element={<LessonsToRisksDefaultsPage />} />
      {/* v285 (monorepo v1368): benefits after closure defaults */}
      <Route path="benefits-after-closure" element={<BenefitsAfterClosureDefaultsPage />} />
      {/* v287 (monorepo v1369): offline field capture defaults */}
      <Route path="field-capture" element={<FieldCaptureDefaultsPage />} />
      {/* v288 (monorepo v1370): approvals on the move — defaults, provider, usage and top-ups */}
      <Route path="messaging-approvals" element={<MessagingApprovalsPage />} />
      <Route path="portal-defaults" element={<PortalDefaultsPage />} />
      <Route path="donor-reporting-defaults" element={<DonorReportingDefaultsPage />} />
      <Route path="training-teams" element={<TrainingTeamsPage />} />
      <Route path="accounting-export" element={<AccountingExportPage />} />
      <Route path="tracker-sync" element={<TrackerSyncPage />} />
      {/* v219 (monorepo v1352): background jobs catalogue, runs and work items */}
      <Route path="background-jobs" element={<BackgroundJobsPage />} />
      {/* monorepo v1352 Slice 3: housekeeping settings (static paths before :code) */}
      <Route path="background-jobs/housekeeping" element={<BackgroundJobHousekeepingPage />} />
      <Route path="background-jobs/housekeeping/run-history" element={<BackgroundJobHousekeepingEditPage kind="run-history" />} />
      <Route path="background-jobs/housekeeping/retention/:key" element={<BackgroundJobHousekeepingEditPage kind="retention" />} />
      <Route path="background-jobs/housekeeping/storage/:key" element={<BackgroundJobHousekeepingEditPage kind="storage" />} />
      <Route path="background-jobs/:code" element={<BackgroundJobDetailPage />} />
      <Route path="api-usage" element={<ApiUsagePage />} />
      <Route path="maintenance-mode" element={<MaintenanceModePage />} />
      <Route path="system-health" element={<SystemHealthPage />} />
      <Route path="currencies" element={<CurrencyListPage />} />
      <Route path="exchange-rates" element={<ExchangeRateListPage />} />
      <Route path="countries" element={<CountryListPage />} />
      <Route path="id-generation-rules" element={<IDGenerationRulesPage />} />
      <Route path="id-generation-rule-form" element={<IDGenerationRuleFormPage />} />
      <Route path="id-generated-list" element={<GeneratedIDsPage />} />
      <Route path="id-to-application-report" element={<IdToApplicationReportPage />} />
      <Route path="notification-templates" element={<NotificationTemplatesPage />} />
      <Route path="notification-template-form" element={<NotificationTemplateFormPage />} />
      <Route path="alert-rules" element={<AlertRulesPage />} />
      <Route path="alert-rule-form" element={<AlertRuleFormPage />} />
      <Route path="test-dashboard" element={<TestDashboardPage />} />
      <Route path="test-suite-detail" element={<TestSuiteDetailPage />} />
      <Route path="test-run-detail" element={<TestRunDetailPage />} />
      <Route path="test-result-detail" element={<TestResultDetailPage />} />
      <Route path="test-fix-patterns" element={<TestFixPatternsPage />} />
      <Route path="email-provider" element={<EmailProviderConfigPage />} />
      <Route path="professional-roles" element={<ProfessionalRolesPage />} />
      <Route path="professional-role-form" element={<ProfessionalRoleFormPage />} />
      <Route path="industry-categories" element={<IndustryCategoriesPage />} />
      <Route path="industry-category-form" element={<IndustryCategoryFormPage />} />
      <Route path="industry-segments" element={<IndustrySegmentsPage />} />
      <Route path="industry-segment-form" element={<IndustrySegmentFormPage />} />
      <Route path="industry-packs" element={<IndustryPacksPage />} />
      <Route path="industry-pack-form" element={<IndustryPackFormPage />} />
      <Route path="*" element={<Navigate to="system-settings" replace />} />
    </Routes>
  )
}
