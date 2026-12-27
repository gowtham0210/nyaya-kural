import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/exam.dart';
import '../features/arena/arena_screens.dart';
import '../features/auth/auth_screens.dart';
import '../features/chat/chat_widgets.dart';
import '../features/discover/discover_screens.dart';
import '../features/home/home_screen.dart';
import '../features/laws/laws_screens.dart';
import '../features/learn/learn_screens.dart';
import '../features/learn/path_screen.dart';
import '../features/mock/mock_screens.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/practice/practice_screens.dart';
import '../features/practice/tools_screens.dart';
import '../features/pro/pro_screens.dart';
import '../features/profile/profile_screens.dart';
import '../features/quiz/quiz_result_screen.dart';
import '../features/quiz/quiz_screen.dart';
import '../features/review/review_screens.dart';
import '../core/app_env.dart';
import '../features/auth/account_gate.dart';
import '../features/faq/faq_models.dart' show LegalFaq;
import '../features/faq/faq_screen.dart';
import 'routes.dart';
import 'shell.dart';

GoRoute _r(String path, Widget Function(BuildContext, GoRouterState) b) => GoRoute(path: path, builder: b);

/// Every screen is declared here. Tabs live in a [StatefulShellRoute] so each
/// keeps its scroll position; everything else is a top-level route.
GoRouter createRouter({String initialLocation = R.splash}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      _r(R.splash, (_, _) => const SplashScreen()),
      _r(R.welcome, (_, _) => const WelcomeScreen()),
      _r(R.language, (_, _) => const OnbLanguageScreen()),
      _r(R.goal, (_, _) => const OnbGoalScreen()),
      _r(R.plan, (_, _) => const OnbPlanScreen()),
      _r(R.firstWin, (_, _) => const OnbFirstWinScreen()),
      _r(R.reminders, (_, _) => const OnbRemindersScreen()),
      _r(R.signIn, (_, _) => const SignInScreen()),
      _r(R.signUp, (_, s) => SignUpScreen(mode: s.extra as String?)),
      _r(R.otp, (_, s) => s.extra is PhoneSignup ? OtpScreen(phone: '+91 ${(s.extra as PhoneSignup).phone}', signup: s.extra as PhoneSignup) : OtpScreen(phone: (s.extra as String?) ?? '+91 98765 43210')),
      _r(R.forgot, (_, _) => const ForgotPasswordScreen()),
      _r(R.resetDone, (_, s) => ResetPasswordScreen(token: s.uri.queryParameters['token'])),

      StatefulShellRoute(
        builder: (_, _, shell) => AppShell(shell: shell),
        navigatorContainerBuilder: (_, shell, children) => FadeThroughBranches(index: shell.currentIndex, children: children),
        branches: [
          StatefulShellBranch(routes: [_r(R.home, (_, _) => const HomeScreen())]),
          StatefulShellBranch(routes: [_r(R.practice, (_, _) => const PracticeScreen())]),
          // The centre tab is the learning path. Arena is reached from the top of it, so it is not a tab of its own: it is the last
          // branch (no bottom-bar item; the shell keeps "Path" selected while it is open) and every `go(R.arena)` still lands on it.
          StatefulShellBranch(routes: [_r(R.path, (_, _) => const PathScreen())]),
          StatefulShellBranch(routes: [_r(R.discover, (_, _) => const DiscoverScreen())]),
          StatefulShellBranch(routes: [_r(R.profile, (_, _) => const AccountGate(child: ProfileScreen()))]),
          StatefulShellBranch(routes: [_r(R.arena, (_, _) => const AccountGate(reason: 'Battles and leagues need an account, so your scores and rewards are yours.', child: ArenaScreen()))]),
        ],
      ),

      // Quiz and review
      _r(R.quiz, (_, _) => const QuizScreen()),
      _r(R.quizResult, (_, _) => const QuizResultScreen()),
      _r(R.ask, (_, s) => AskSeniorScreen(initial: s.extra is String ? s.extra as String : null, faq: s.extra is LegalFaq ? s.extra as LegalFaq : null)),
      _r(R.review, (_, _) => const ReviewIntroScreen()),
      _r(R.reviewSession, (_, _) => const ReviewSessionScreen()),
      _r(R.reviewSummary, (_, _) => const ReviewSummaryScreen()),

      // Learning and practice
      // The old "Full path" page now is the Path tab; the old address keeps working.
      GoRoute(path: R.learn, redirect: (_, _) => R.path),
      _r('/learn/:id', (_, s) => ChapterScreen(chapterId: s.pathParameters['id']!)),
      _r('/practice/subject/:id', (_, s) => SubjectScreen(subjectId: s.pathParameters['id']!)),
      _r(R.mistakes, (_, _) => const MistakesScreen()),
      _r(R.flashcards, (_, _) => const FlashcardsScreen()),
      _r(R.oldNew, (_, _) => const OldNewScreen()),
      _r(R.clatHub, (_, _) => const ExamHubScreen(kind: ExamKind.clat)),
      _r(R.aibeHub, (_, _) => const ExamHubScreen(kind: ExamKind.aibe)),
      _r(R.search, (_, _) => const SearchScreen()),
      if (AppEnv.legalFaqPreview) _r(R.legalFaq, (_, _) => const LegalFaqScreen()),

      // Laws
      _r(R.laws, (_, _) => const LawsScreen()),
      _r('/laws/:act', (_, s) => ActScreen(actId: s.pathParameters['act']!)),
      _r('/laws/:act/:id', (_, s) => SectionScreen(actId: s.pathParameters['act']!, sectionId: s.pathParameters['id']!)),

      // Discover
      _r('/discover/judgment/:id', (_, s) => JudgmentScreen(id: s.pathParameters['id']!)),
      _r('/discover/rights/:id', (_, s) => RightsScreen(id: s.pathParameters['id']!)),
      _r('/discover/article/:id', (_, s) => ArticleScreen(id: s.pathParameters['id']!)),
      _r(R.highCourt, (_, _) => const FeedListScreen(courts: true)),
      _r(R.news, (_, _) => const FeedListScreen(courts: false)),
      _r(R.tips, (_, _) => const TipsScreen()),
      _r('/tip/:id', (_, s) => TipScreen(id: s.pathParameters['id']!)),
      _r(R.saved, (_, _) => const SavedScreen()),

      // Arena
      _r(R.promotion, (_, _) => const PromotionScreen()),
      _r(R.battle, (_, _) => const BattleLobbyScreen()),
      _r(R.battleMatch, (_, _) => const BattleMatchScreen()),
      _r(R.battleLive, (_, _) => const BattleLiveScreen()),
      _r(R.battleVerdict, (_, _) => const BattleVerdictScreen()),

      // Mock exams
      _r(R.mock, (_, _) => const MockDashboardScreen()),
      _r(R.mockHistory, (_, _) => const MockHistoryScreen()),
      _r('/mock/exam/:id', (_, s) => MockInstructionsScreen(id: s.pathParameters['id']!)),
      _r('/mock/attempt/:id', (_, s) => MockAttemptScreen(id: s.pathParameters['id']!)),
      _r('/mock/result/:id', (_, s) => MockResultScreen(id: s.pathParameters['id']!)),
      _r('/mock/review/:id', (_, s) => MockReviewScreen(id: s.pathParameters['id']!)),

      // Profile and settings
      _r(R.collection, (_, _) => const CollectionScreen()),
      _r(R.editProfile, (_, _) => const EditProfileScreen()),
      _r(R.settings, (_, _) => const SettingsScreen()),
      _r(R.settingsLanguage, (_, _) => const LanguageScreen()),
      _r(R.settingsNotifications, (_, _) => const NotificationSettingsScreen()),
      _r(R.settingsGoal, (_, _) => const GoalSettingsScreen()),
      _r(R.notifications, (_, _) => const NotificationsScreen()),
      _r('/legal/:doc', (_, s) => LegalScreen(doc: s.pathParameters['doc']!)),

      // Pro
      _r(R.pro, (_, s) => ProScreen(reason: s.extra as String?)),
      _r(R.proWelcome, (_, _) => const ProWelcomeScreen()),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('That page does not exist.'),
            const SizedBox(height: 12),
            TextButton(onPressed: () => context.go(R.home), child: const Text('Go Home')),
          ]),
        ),
      ),
    ),
  );
}
