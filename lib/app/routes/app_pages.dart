import 'package:get/get.dart';

import '../core/app_theme.dart';
import '../modules/activation/auth_intent.dart';
import '../modules/activation/download.dart';
import '../modules/activation/phone.dart';
import '../modules/activation/pin_create.dart';
import '../modules/activation/role_gate.dart';
import '../modules/activation/sms_code.dart';
import '../modules/lock/blocked.dart';
import '../modules/lock/revoked.dart';
import '../modules/lock/unlock.dart';
import '../modules/commerce/quick_expense.dart';
import '../modules/commerce/quick_sale.dart';
import '../modules/producer/correction_request.dart';
import '../modules/producer/new_producer.dart';
import '../modules/producer/producer_detail.dart';
import '../modules/producer/producer_space.dart';
import '../modules/producer_app/producer_crop_detail.dart';
import '../modules/producer_app/producer_crops_list.dart';
import '../modules/producer_app/producer_finances.dart';
import '../modules/producer_app/producer_login.dart';
import '../modules/producer_app/producer_plots_map.dart';
import '../modules/producer_app/producer_register.dart';
import '../modules/producer_app/producer_welcome.dart';
import '../modules/account/delete_account.dart';
import '../modules/account/edit_profile.dart';
import '../modules/account/legal.dart';
import '../modules/producer_space/dossier_page.dart';
import '../modules/producer_space/money_forms.dart';
import '../modules/producer_space/producer_shell.dart';
import '../modules/account/my_fiche.dart';
import '../modules/shell/shell.dart';
import '../modules/splash/splash.dart';
import '../modules/survey/crop_calendar.dart';
import '../modules/survey/crops.dart';
import '../modules/survey/plot_validate.dart';
import '../modules/survey/survey.dart';
import '../modules/survey/survey_done.dart';
import '../modules/sync/fix.dart';
import '../modules/sync/success.dart';
import '../modules/sync/sync.dart';
import '../modules/account/account_settings.dart';
import '../modules/producer_app/producer_planning.dart';
import '../modules/tech/tech_field_pages.dart';
import 'app_routes.dart';
import 'slide_push_transition.dart';

/// Chaque famille d'écran a sa transition : pages poussées vers la gauche pour l'activation,
/// fondu-zoom pour les états d'alerte, montée par le bas pour les formulaires.
abstract final class AppPages {
  static final pages = <GetPage>[
    GetPage(
        name: Routes.splash,
        page: () => const SplashView(),
        binding: BindingsBuilder.put(() => SplashController())),
    GetPage(
      name: Routes.roleGate,
      page: () => const RoleGateView(),
      binding: BindingsBuilder.put(() => RoleGateController()),
      // Arrive en fondu (démarrage), puis glisse sous la page suivante.
      customTransition: NaturalSlideTransition(fadeIn: true),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.authIntent,
      page: () => const AuthIntentView(),
      binding: BindingsBuilder.put(() => AuthIntentController()),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.phone,
      page: () => const PhoneView(),
      binding: BindingsBuilder.put(() => PhoneController()),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.producerWelcome,
      page: () => const ProducerWelcomeView(),
      transition: Transition.fadeIn,
      transitionDuration: Motion.medium,
    ),
    GetPage(
      name: Routes.producerLogin,
      page: () => const ProducerLoginView(),
      binding: BindingsBuilder.put(() => ProducerLoginController()),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.producerRegister,
      page: () => const ProducerRegisterView(),
      binding: BindingsBuilder.put(() => ProducerRegisterController()),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.producerHome,
      // Espace producteur (distinct du technicien) : Accueil, Argent, Cultures, Profil.
      page: () => const ProducerShellView(),
      binding: ProducerShellBinding(),
      transition: Transition.fadeIn,
      transitionDuration: Motion.medium,
    ),
    GetPage(
      name: Routes.producerExpenseNew,
      page: () => const ExpenseFormView(),
      transition: Transition.downToUp,
      transitionDuration: Motion.page,
    ),
    GetPage(
      name: Routes.producerSaleNew,
      page: () => const SaleFormView(),
      transition: Transition.downToUp,
      transitionDuration: Motion.page,
    ),
    GetPage(
      name: Routes.smsCode,
      page: () => const SmsCodeView(),
      binding: BindingsBuilder.put(() => SmsCodeController()),
      customTransition: SlidePushTransition(),
    ),
    GetPage(
      name: Routes.pinCreate,
      page: () => const PinCreateView(),
      binding: BindingsBuilder.put(() => PinCreateController()),
      customTransition: SlidePushTransition(),
    ),
    GetPage(
      name: Routes.download,
      page: () => const DownloadView(),
      binding: BindingsBuilder.put(() => DownloadController()),
      customTransition: SlidePushTransition(),
    ),
    GetPage(
      name: Routes.unlock,
      page: () => const UnlockView(),
      binding: BindingsBuilder.put(() => UnlockController()),
      transition: Transition.fadeIn,
      transitionDuration: Motion.slow,
    ),
    GetPage(
      name: Routes.blocked,
      page: () => const BlockedView(),
      binding: BindingsBuilder.put(() => BlockedController()),
      // Ouverture naturelle, de la droite vers la gauche, comme les écrans d'activation.
      customTransition: SlidePushTransition(),
      transitionDuration: Motion.slow,
    ),
    GetPage(
        name: Routes.revoked,
        page: () => const RevokedView(),
        transition: Transition.zoom),
    GetPage(
      name: Routes.shell,
      page: () => const ShellView(),
      binding: ShellBinding(),
      transition: Transition.fadeIn,
      transitionDuration: Motion.slow,
    ),
    GetPage(
        name: Routes.producer,
        page: () => const ProducerDetailView(),
        binding: BindingsBuilder.put(() => ProducerDetailController())),
    GetPage(
      name: Routes.newProducer,
      page: () => const NewProducerView(),
      binding: BindingsBuilder.put(() => NewProducerController()),
      transition: Transition.downToUp,
    ),
    GetPage(name: Routes.producerSpace, page: () => const ProducerSpaceView()),
    GetPage(
      name: Routes.correctionRequest,
      page: () => const CorrectionRequestView(),
      binding: BindingsBuilder.put(() => CorrectionRequestController()),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.survey,
      page: () => const SurveyView(),
      binding: BindingsBuilder.put(() => SurveyController()),
      transition: Transition.downToUp,
    ),
    GetPage(
        name: Routes.surveyDone,
        page: () => const SurveyDoneView(),
        transition: Transition.zoom),
    GetPage(
      name: Routes.plotValidate,
      page: () => const PlotValidateView(),
      binding: BindingsBuilder.put(() => PlotValidateController()),
      transition: Transition.downToUp,
    ),
    GetPage(
        name: Routes.crops,
        page: () => const CropsView(),
        binding: BindingsBuilder.put(() => CropsController())),
    GetPage(
        name: Routes.cropCalendar,
        page: () => const CropCalendarView(),
        transition: Transition.cupertino),
    GetPage(
      name: Routes.quickSale,
      page: () => const QuickSaleView(),
      binding: BindingsBuilder.put(() => QuickSaleController()),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.quickExpense,
      page: () => const QuickExpenseView(),
      binding: BindingsBuilder.put(() => QuickExpenseController()),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.techPrices,
      page: () => const TechPricesPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.techOperations,
      page: () => const TechOperationsPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.techDossiers,
      page: () => const TechDossiersPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.techAssist,
      page: () => const TechAssistPlanPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.techAgro,
      page: () => const TechAgroBrowsePage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.techPerimeter,
      page: () => const TechPerimeterPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.techAlerts,
      page: () => const TechAlertsPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.producerCampaigns,
      page: () => const ProducerCampaignsPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.producerPlans,
      page: () => const ProducerPlansPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.producerStats,
      page: () => const ProducerStatsPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.producerDossier,
      page: () => const MyDossierView(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.producerCrop,
      page: () => const ProducerCropDetailPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.producerCrops,
      page: () => const ProducerCropsListPage(),
      transition: Transition.cupertino,
    ),
    GetPage(
      name: Routes.producerPlotsMap,
      page: () => const ProducerPlotsMapPage(),
      transition: Transition.fadeIn,
    ),
    GetPage(
      name: Routes.producerFinances,
      page: () => const ProducerFinancesPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
      name: Routes.accountEdit,
      page: () => const EditProfileView(),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.accountFiche,
      page: () => const MyFicheView(),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.legal,
      page: () => const LegalMenuView(),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.legalDoc,
      page: () => const LegalDocView(),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.accountDelete,
      page: () => const DeleteAccountView(),
      customTransition: NaturalSlideTransition(),
      transitionDuration: NaturalSlideTransition.duration,
    ),
    GetPage(
      name: Routes.accountSettings,
      page: () => const AccountSettingsPage(),
      transition: Transition.downToUp,
    ),
    GetPage(
        name: Routes.sync,
        page: () => const SyncView(),
        binding: BindingsBuilder.put(() => SyncController())),
    GetPage(
      name: Routes.fix,
      page: () => const FixView(),
      binding: BindingsBuilder.put(() => FixController()),
      transition: Transition.downToUp,
    ),
    // Transition standard (cupertino) : arrive de la droite en repoussant la page précédente,
    // repart vers la droite. Pas de retour par geste : la fiche est déjà enregistrée.
    GetPage(
        name: Routes.success,
        page: () => const SuccessView(),
        transition: Transition.cupertino,
        popGesture: false),
  ];
}
