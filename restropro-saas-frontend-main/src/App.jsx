import React, { useEffect, useState } from "react";
import { BrowserRouter, Routes, Route, Navigate } from "react-router-dom";
import { Toaster } from "react-hot-toast";
import PrivateRoute from "./helpers/PrivateRoute";
import LoginPage from "./views/LoginPage";
import DesktopLoginPage from "./views/DesktopLoginPage";
import DesktopLoginCompletePage from "./views/DesktopLoginCompletePage";
import DashboardLayout from "./views/DashboardLayout";
import DashboardPage from "./views/DashboardPage";
import POSPage from "./views/POSPage";
import OrdersPage from "./views/OrdersPage";
import OnlineOrdersPage from "./views/OnlineOrdersPage";
import KitchenPage from "./views/KitchenPage";
import ReservationPage from "./views/ReservationPage";
import WaitlistPage from "./views/WaitlistPage";
import WaitlistStatusPage from "./views/WaitlistStatusPage";
import CustomersPage from "./views/CustomersPage";
import CustomerDuesPage from "./views/CustomerDuesPage";
import Customer360Page from "./views/Customer360Page";
import InvoicesPage from "./views/InvoicesPage";
import InvoiceAuditLogsPage from "./views/InvoiceAuditLogsPage";
import UsersPage from "./views/UsersPage";
import RosterShiftsPage from "./views/RosterShiftsPage";
import AttendancePage from "./views/AttendancePage";
import ReportsPage from "./views/ReportsPage";
import ExpensesPage from "./views/ExpensesPage";
import SettingsPage from "./views/SettingsPage";
import SettingsHomePage from "./views/SettingsViews/SettingsHomePage";
import SettingDetailsPage from "./views/SettingsViews/SettingDetailsPage";
import PrintSettingsPage from "./views/SettingsViews/PrintSettingsPage";
import ThermalPrintersPage from "./views/SettingsViews/ThermalPrintersPage";
import KitchenStationsSettingsPage from "./views/SettingsViews/KitchenStationsSettingsPage";
import PmsSettingsPage from "./views/SettingsViews/PmsSettingsPage";
import TelegramSettingsPage from "./views/SettingsViews/TelegramSettingsPage";
import SmsSettingsPage from "./views/SettingsViews/SmsSettingsPage";
import DeliveryAppsSettingsPage from "./views/SettingsViews/DeliveryAppsSettingsPage";
import OnlineOrderingSettingsPage from "./views/SettingsViews/OnlineOrderingSettingsPage";
import StaffAlertsSettingsPage from "./views/SettingsViews/StaffAlertsSettingsPage";
import TablesSettingsPage from "./views/SettingsViews/TableSettingsPage";
import TablesPage from "./views/TablesPage";
import TableAssignmentsPage from "./views/SettingsViews/TableAssignmentsPage";
import MenuItemsSettingsPage from "./views/SettingsViews/MenuItemsSettingsPage";
import TaxSetupPage from "./views/SettingsViews/TaxSetupPage";
import PaymentTypesPage from "./views/SettingsViews/PaymentTypesPage";
import RegistersSettingsPage from "./views/SettingsViews/RegistersSettingsPage";
import LoyaltySettingsPage from "./views/SettingsViews/LoyaltySettingsPage";
import DevicesPage from "./views/SettingsViews/DevicesPage";
import POSLayoutSettingsPage from "./views/SettingsViews/POSLayoutSettingsPage";
import ContactSupport from "./views/SettingsViews/ContactSupportPage";
import NetworkSpeedTestPage from "./views/SettingsViews/NetworkSpeedTestPage";
import UserGuidePage from "./views/UserGuidePage";
import CategoriesPage from "./views/SettingsViews/CategoriesPage";
import AddonsLibraryPage from "./views/SettingsViews/AddonsLibraryPage";
import CombosSettingsPage from "./views/SettingsViews/CombosSettingsPage";
import MenuLanguageSettingsPage from "./views/SettingsViews/MenuLanguageSettingsPage";
import MenuItemViewPage from "./views/SettingsViews/MenuItemViewPage";
import { NavbarContext } from "./contexts/NavbarContext";
import { getIsNavbarCollapsed } from "./helpers/NavbarSettings";
import PrintReceiptPage from "./views/PrintReceiptPage";
import PrintTokenPage from "./views/PrintTokenPage";
import NoAccessPage from "./views/NoAccessPage";
import ProfilePage from "./views/ProfilePage";
import PromotionsPage from "./views/PromotionsPage";
import { SCOPES } from "./config/scopes";
import ScopeProtectedRoute from "./helpers/ScopeProtectedRoute";
import RequiresSingleBusiness from "./components/RequiresSingleBusiness";
import { SocketProvider } from "./contexts/SocketContext";
import RegistrationPage from "./views/RegistrationPage";
import ForgotPasswordPage from "./views/ForgotPasswordPage";
import InActiveSubscriptionPage from "./views/InActiveSubscriptionPage";
import PaymentSuccessPage from "./views/PaymentSuccessPage";
import PaymentCancelledPage from "./views/PaymentCancelledPage";
import ResetPasswordPage from "./views/ResetPasswordPage";
import QRMenuPage from "./views/QRMenuPage";
import SuperAdminProtectedRoute from "./helpers/SuperAdminProtectedRoute";
import SuperAdminLoginPage from "./views/SuperAdmin/LoginPage";
import SuperAdminDashboadLayout from "./views/SuperAdmin/SuperAdminDashboadLayout";
import SuperAdminDashboardPage from "./views/SuperAdmin/SuperAdminDashboardPage";
import SuperAdminContactSupportPage from "./views/SuperAdmin/SuperAdminContactSupportPage";
import SuperAdminTenantsPage from "./views/SuperAdmin/SuperAdminTenantsPage";
import SuperAdminReportsPage from "./views/SuperAdmin/SuperAdminReportsPage";
import SuperAdminTenantSubscriptionHistoryPage from "./views/SuperAdmin/SuperAdminTenantSubscriptionHistoryPage";
import CartPage from "./views/CartPage";
import OrderSuccessPage from "./views/OrderSuccessPage";
import OrderFailedPage from "./views/OrderFailedPage";
import CustomersImportPage from "./views/CustomersImportPage";
import FeedbackCollectPage from "./views/FeedbackCollectPage";
import FeedbackCollectSuccessPage from "./views/FeedbackCollectSuccessPage";
import FeedbackPage from "./views/FeedbackPage";
import LanguagePage from "./views/LanguagePage";
import InventoryPage from "./views/InventoryPage";
import InventoryLogsPage from "./views/InventoryLogsPage";
import InventoryDashboardPage from "./views/InventoryDashboard";
import StockAdjustmentsListPage from "./views/StockAdjustmentsListPage";
import AddStockAdjustmentPage from "./views/AddStockAdjustmentPage";
import StockTransfersListPage from "./views/StockTransfersListPage";
import AddStockTransferPage from "./views/AddStockTransferPage";
import SuppliersPage from "./views/SuppliersPage";
import PurchaseOrdersPage from "./views/PurchaseOrdersPage";
import { ThemeProvider } from "./contexts/ThemeContext";
import MyToaster from "./components/MyToaster";
import SuperAdminPlansPage from "./views/SuperAdmin/SuperAdminPlansPage";
import SuperAdminPlanDetails from "./views/SuperAdmin/SuperAdminPlanDetails";
import SuperAdminPaymentGatewaysPage from "./views/SuperAdmin/SuperAdminPaymentGatewaysPage";
import SuperAdminGoogleSettingPage from "./views/SuperAdmin/SuperAdminGoogleSettingPage";
import SuperAdminFirebaseConfigPage from "./views/SuperAdmin/SuperAdminFirebaseConfigPage";
import RefreshPage from "./views/RefreshPage";
import SuperAdminImageStoragePage from "./views/SuperAdmin/SuperAdminImageStoragePage";
import SuperAdminBusinessGroupsPage from "./views/SuperAdmin/SuperAdminBusinessGroupsPage";
import SuperAdminBusinessGroupDetailsPage from "./views/SuperAdmin/SuperAdminBusinessGroupDetailsPage";
import { initializeImageStorage } from "./services/ImageStorageService";
import OrderStatusDisplayPage from "./views/OrderStatusDisplayPage";
import PublicReceiptPage from "./views/PublicReceiptPage";
import DisplayPage from "./views/DisplayPage";

export default function App() {
  const [isNavbarCollapsed, setIsNavbarCollapsed] = useState(
    getIsNavbarCollapsed()
  );

  // Initialize image storage configuration on app load
  useEffect(() => {
    initializeImageStorage();
  }, []);

  return (
    <SocketProvider>
    <ThemeProvider>
    <NavbarContext.Provider value={[isNavbarCollapsed, setIsNavbarCollapsed]}>
      <BrowserRouter>
        <Routes>
          <Route path="/" element={<LoginPage />} />
          <Route path="/login" element={<LoginPage />} />
          <Route path="/desktop-login" element={<DesktopLoginPage />} />
          <Route path="/desktop-login/complete" element={<DesktopLoginCompletePage />} />
          <Route path="/register" element={<RegistrationPage />} />
          <Route path="/forgot-password" element={<ForgotPasswordPage />} />
          <Route path="/reset-password" element={<ResetPasswordPage />} />
          <Route path="/print-receipt" element={<PrintReceiptPage />} />
          <Route path="/print-token" element={<PrintTokenPage />} />
          <Route path="/no-access" element={<NoAccessPage />} />
          <Route path="/success" element={<PaymentSuccessPage />} />
          <Route path="/cancelled-payment" element={<PaymentCancelledPage />} />
          <Route path="/refresh" element={<RefreshPage/>} />

          <Route path="/dashboard/inactive-subscription" element={<InActiveSubscriptionPage />} />

          <Route path="/m/:qrcode" element={<QRMenuPage />} />
          <Route path="/m/:qrcode/cart" element={<CartPage />} />
          <Route path="/m/order-success" element={<OrderSuccessPage />} />
          <Route path="/m/order-failed" element={<OrderFailedPage />} />

          <Route path="/m/:qrcode/feedback" element={<FeedbackCollectPage />} />
          <Route path="/m/:qrcode/feedback/success" element={<FeedbackCollectSuccessPage />} />
          <Route path="/order-status/:qrcode" element={<OrderStatusDisplayPage />} />
          <Route path="/r/:token" element={<PublicReceiptPage />} />
          <Route path="/w/:code" element={<WaitlistStatusPage />} />
          <Route
            path="/customer/pos/:roomId"
            element={
              <PrivateRoute>
                <ScopeProtectedRoute scopes={[SCOPES.POS]}>
                  <DisplayPage />
                </ScopeProtectedRoute>
              </PrivateRoute>
            }
          />

          {/* app routes */}
          <Route
            path="/dashboard"
            element={
              <PrivateRoute>
                <DashboardLayout />
              </PrivateRoute>
            }
          >
            <Route
              path=""
              element={
                <ScopeProtectedRoute scopes={[SCOPES.DASHBOARD]}>
                  <DashboardPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="home"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.DASHBOARD]}>
                  <DashboardPage />
                </ScopeProtectedRoute>
              }
            />
            <Route path="profile" element={<ProfilePage />} />

            <Route
              path="pos"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.POS]}>
                  <RequiresSingleBusiness><POSPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="tables"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.POS,
                    SCOPES.SETTINGS,
                    SCOPES.DASHBOARD,
                  ]}
                >
                  <RequiresSingleBusiness><TablesPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="orders"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.POS,
                    SCOPES.ORDERS,
                    SCOPES.ORDER_STATUS,
                    SCOPES.ORDER_STATUS_DISPLAY,
                  ]}
                >
                  <OrdersPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="online-orders"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.POS,
                    SCOPES.ORDERS,
                    SCOPES.UPDATE_ORDER,
                  ]}
                >
                  <RequiresSingleBusiness><OnlineOrdersPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="kitchen"
              element={
                <ScopeProtectedRoute
                  scopes={[SCOPES.KITCHEN, SCOPES.KITCHEN_DISPLAY]}
                >
                  <RequiresSingleBusiness><KitchenPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="reservation"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.RESERVATIONS,
                    SCOPES.VIEW_RESERVATIONS,
                    SCOPES.MANAGE_RESERVATIONS,
                  ]}
                >
                  <ReservationPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="waitlist"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.RESERVATIONS,
                    SCOPES.MANAGE_RESERVATIONS,
                    SCOPES.POS,
                  ]}
                >
                  <RequiresSingleBusiness><WaitlistPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customers"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                  ]}
                >
                  <CustomersPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customer-dues"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                    SCOPES.POS,
                  ]}
                >
                  <CustomerDuesPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customer-groups"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                  ]}
                >
                  <CustomersPage initialTab="groups" />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customers/groups"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                  ]}
                >
                  <CustomersPage initialTab="groups" />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customers/:phone/insights"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                  ]}
                >
                  <Customer360Page />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="customers/import"
              element={
                <ScopeProtectedRoute
                  scopes={[
                    SCOPES.CUSTOMERS,
                    SCOPES.VIEW_CUSTOMERS,
                    SCOPES.MANAGE_CUSTOMERS,
                  ]}
                >
                  <CustomersImportPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="invoices"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVOICES]}>
                  <InvoicesPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="promotions"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.SETTINGS, SCOPES.POS, SCOPES.ORDERS]}>
                  <PromotionsPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <InventoryPage/>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/dashboard"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <InventoryDashboardPage/>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/stock-movements"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <InventoryLogsPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/adjustments"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <StockAdjustmentsListPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/adjustments/add"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <AddStockAdjustmentPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/transfers"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <StockTransfersListPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="inventory/transfers/add"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <AddStockTransferPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="suppliers"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <SuppliersPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="purchase-orders"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.INVENTORY]}>
                  <PurchaseOrdersPage />
                </ScopeProtectedRoute>
              }
            />
            <Route path="users" element={<ScopeProtectedRoute scopes={[SCOPES.USER]}><UsersPage /></ScopeProtectedRoute>} />
            <Route
              path="shifts-roster"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.USER, SCOPES.SETTINGS]}>
                  <RosterShiftsPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="attendance"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.REPORTS, SCOPES.USER, SCOPES.SETTINGS]}>
                  <AttendancePage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="reports"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.REPORTS]}>
                  <ReportsPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="expenses"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.REPORTS, SCOPES.SETTINGS]}>
                  <RequiresSingleBusiness><ExpensesPage /></RequiresSingleBusiness>
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="reports/:reportId"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.REPORTS]}>
                  <ReportsPage />
                </ScopeProtectedRoute>
              }
            />
            <Route
              path="audit-logs"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.VIEW_INVOICE_AUDIT_LOG]}>
                  <InvoiceAuditLogsPage />
                </ScopeProtectedRoute>
              }
            />

            <Route
              path="feedbacks"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.FEEDBACK]}>
                  <FeedbackPage />
                </ScopeProtectedRoute>
              }
            />

            <Route path="devices" element={<DevicesPage />} />
            <Route path="contact-support" element={<ContactSupport />} />
            <Route path="user-guide" element={<UserGuidePage />} />
            <Route path="language" element={<LanguagePage />} />

            <Route
              path="settings"
              element={
                <ScopeProtectedRoute scopes={[SCOPES.SETTINGS]}>
                  <SettingsPage />
                </ScopeProtectedRoute>
              }
            >
              <Route path="" element={<SettingsHomePage />} />
              <Route path="details" element={<RequiresSingleBusiness><SettingDetailsPage /></RequiresSingleBusiness>} />
              <Route path="print-settings" element={<RequiresSingleBusiness><PrintSettingsPage /></RequiresSingleBusiness>} />
              <Route path="telegram" element={<RequiresSingleBusiness><TelegramSettingsPage /></RequiresSingleBusiness>} />
              <Route path="sms" element={<RequiresSingleBusiness><SmsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="delivery-apps" element={<RequiresSingleBusiness><DeliveryAppsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="online-ordering" element={<RequiresSingleBusiness><OnlineOrderingSettingsPage /></RequiresSingleBusiness>} />
              <Route path="staff-alerts" element={<RequiresSingleBusiness><StaffAlertsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="hotel-pms" element={<RequiresSingleBusiness><PmsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="thermal-printers" element={<RequiresSingleBusiness><ThermalPrintersPage /></RequiresSingleBusiness>} />
              <Route path="kitchen-stations" element={<RequiresSingleBusiness><KitchenStationsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="tables" element={<RequiresSingleBusiness><TablesSettingsPage /></RequiresSingleBusiness>} />
              <Route path="table-assignments" element={<RequiresSingleBusiness><TableAssignmentsPage /></RequiresSingleBusiness>} />
              <Route path="menu-items" element={<RequiresSingleBusiness><MenuItemsSettingsPage /></RequiresSingleBusiness>} />
              <Route path="menu-items/:id" element={<RequiresSingleBusiness><MenuItemViewPage /></RequiresSingleBusiness>} />
              <Route path="menu-items/addons" element={<RequiresSingleBusiness><AddonsLibraryPage /></RequiresSingleBusiness>} />
              <Route path="menu-items/combos" element={<RequiresSingleBusiness><CombosSettingsPage /></RequiresSingleBusiness>} />
              <Route
                path="menu-items/categories"
                element={<RequiresSingleBusiness><CategoriesPage /></RequiresSingleBusiness>}
              />
              <Route path="menu-languages" element={<RequiresSingleBusiness><MenuLanguageSettingsPage /></RequiresSingleBusiness>} />
              <Route path="menu-language" element={<Navigate to="/dashboard/settings/menu-languages" replace />} />
              <Route path="tax-setup" element={<RequiresSingleBusiness><TaxSetupPage /></RequiresSingleBusiness>} />
              <Route path="payment-types" element={<RequiresSingleBusiness><PaymentTypesPage /></RequiresSingleBusiness>} />
              <Route path="registers" element={<RequiresSingleBusiness><RegistersSettingsPage /></RequiresSingleBusiness>} />
              <Route path="loyalty" element={<RequiresSingleBusiness><LoyaltySettingsPage /></RequiresSingleBusiness>} />
              <Route path="pos-layout" element={<POSLayoutSettingsPage />} />
              <Route path="network-speed" element={<NetworkSpeedTestPage />} />
            </Route>
          </Route>
          {/* app routes */}


          {/* superadmin routes */}
          <Route path="/superadmin" element={<SuperAdminLoginPage />} />
          <Route path="/superadmin/login" element={<SuperAdminLoginPage />} />
          <Route path="/superadmin/dashboard" element={<PrivateRoute><SuperAdminDashboadLayout/></PrivateRoute>}>
            <Route path="" element={<SuperAdminProtectedRoute><SuperAdminDashboardPage /></SuperAdminProtectedRoute>} />
            <Route path="home" element={<SuperAdminProtectedRoute><SuperAdminDashboardPage /></SuperAdminProtectedRoute>} />
            <Route path="plans" element={<SuperAdminProtectedRoute><SuperAdminPlansPage /></SuperAdminProtectedRoute>} />
            <Route path="payment-gateways" element={<SuperAdminProtectedRoute><SuperAdminPaymentGatewaysPage /></SuperAdminProtectedRoute>} />
            <Route path="push-notifications" element={<SuperAdminProtectedRoute><SuperAdminFirebaseConfigPage /></SuperAdminProtectedRoute>} />
            <Route path="tenants" element={<SuperAdminProtectedRoute><SuperAdminTenantsPage /></SuperAdminProtectedRoute>} />
            <Route path="business-groups" element={<SuperAdminProtectedRoute><SuperAdminBusinessGroupsPage /></SuperAdminProtectedRoute>} />
            <Route path="business-groups/:id" element={<SuperAdminProtectedRoute><SuperAdminBusinessGroupDetailsPage /></SuperAdminProtectedRoute>} />
            <Route path="tenants/:id/subscription-history" element={<SuperAdminProtectedRoute><SuperAdminTenantSubscriptionHistoryPage /></SuperAdminProtectedRoute>} />
            <Route path="plans/:id" element={<SuperAdminProtectedRoute><SuperAdminPlanDetails /></SuperAdminProtectedRoute>} />
            <Route path="reports" element={<SuperAdminProtectedRoute><SuperAdminReportsPage /></SuperAdminProtectedRoute>} />
            <Route path="image-storage" element={<SuperAdminProtectedRoute><SuperAdminImageStoragePage /></SuperAdminProtectedRoute>} />
            <Route path="contact-support" element={<SuperAdminProtectedRoute><SuperAdminContactSupportPage /></SuperAdminProtectedRoute>} />
            <Route path="language" element={<LanguagePage />} />
            <Route path="google" element={<SuperAdminProtectedRoute><SuperAdminGoogleSettingPage /></SuperAdminProtectedRoute>} />
            <Route path="google-auth" element={<SuperAdminProtectedRoute><SuperAdminGoogleSettingPage /></SuperAdminProtectedRoute>} />
          </Route>

          {/* superadmin routes */}


        </Routes>
        {/* <Toaster  /> */}
        <MyToaster />
      </BrowserRouter>
    </NavbarContext.Provider>
    </ThemeProvider>
    </SocketProvider>
  );
}
