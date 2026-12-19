import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:e_barangay/services/firebase_portal.dart';
import 'package:e_barangay/theme.dart';
import 'package:e_barangay/screens/catalog.dart';
import 'package:e_barangay/screens/login.dart';
import 'package:e_barangay/screens/dashboard.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = ValueNotifier<int>(0);

  ref.listen(session, (previous, next) {
    if (previous?.valueOrNull?.uid != next.valueOrNull?.uid) {
      refreshNotifier.value++;
    }
  });

  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final isLoggedIn = ref.read(session).valueOrNull != null;
      final location = state.matchedLocation;
      final isGoingToDashboard = location == '/dashboard';
      final isAuthRoute =
          ['/login', '/register', '/staff-login'].contains(location);

      // Guests trying to open the dashboard must sign in first.
      if (isGoingToDashboard && !isLoggedIn) return '/login';

      // Signed-in users skip the login/register pages.
      if (isAuthRoute && isLoggedIn) return '/dashboard';

      // Signed-in users skip Home and land on the dashboard instead.
      if (isLoggedIn && location == '/') return '/dashboard';

      return null;
    },
    routes: [
      ShellRoute(
        builder: (context, state, child) =>
            Shell(path: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/', builder: (c, s) => const Home()),
          GoRoute(
            path: '/services',
            builder: (c, s) => const PublicCatalog(services: true),
          ),
          GoRoute(
            path: '/announcements',
            builder: (c, s) => const PublicCatalog(services: false),
          ),
          GoRoute(
            path: '/login',
            builder: (c, s) => const Login(path: '/login'),
          ),
          GoRoute(
            path: '/register',
            builder: (c, s) => const Login(path: '/register'),
          ),
          GoRoute(
            path: '/staff-login',
            builder: (c, s) => const Login(path: '/staff-login'),
          ),
          GoRoute(path: '/dashboard', builder: (c, s) => const Dashboard()),
        ],
      ),
    ],
  );
});

class PortalApp extends ConsumerWidget {
  const PortalApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'e-Barangay',
      routerConfig: router,
      theme: portalTheme,
      debugShowCheckedModeBanner: false,
    );
  }
}

class Shell extends ConsumerWidget {
  const Shell({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDesktop = MediaQuery.of(context).size.width > 800;
    final isLoggedIn = ref.watch(session).valueOrNull != null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: navy,
        elevation: 1,
        title: Row(
          children: [
            Image.asset(
              'assets/logos/barangay_logo.webp',
              height: 32,
              errorBuilder: (c, e, s) =>
                  const Icon(Icons.image, color: Colors.grey),
            ),
            const SizedBox(width: 12),
            const Text(
              'e-Barangay',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        actions: [
          if (isDesktop) ...[
            // Home is only shown to guests.
            if (!isLoggedIn)
              _navLink(context, '/', 'Home', Icons.home_outlined),

            _navLink(context, '/services', 'Services', Icons.description_outlined),
            _navLink(context, '/announcements', 'Announcements', Icons.campaign_outlined),

            // Dashboard is only shown to signed-in users.
            if (isLoggedIn)
              _navLink(context, '/dashboard', 'Dashboard', Icons.dashboard_outlined),

            const SizedBox(width: 8),
            if (isLoggedIn)
              TextButton.icon(
                onPressed: () async {
                  await auth.signOut();
                  if (context.mounted) context.go('/');
                },
                icon: const Icon(Icons.logout, size: 18, color: Colors.red),
                label: const Text('Sign out', style: TextStyle(color: Colors.red)),
              )
            else
              FilledButton.icon(
                onPressed: () => context.go('/login'),
                icon: const Icon(Icons.login, size: 18),
                label: const Text('Sign in'),
              ),
            const SizedBox(width: 16),
          ],
        ],
      ),
      drawer: !isDesktop ? _buildDrawer(context, isLoggedIn) : null,
      body: Container(
        color: offWhite,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  Widget _navLink(BuildContext context, String route, String label, IconData icon) {
    final selected = path == route;
    return TextButton.icon(
      onPressed: () => context.go(route),
      icon: Icon(icon, size: 18, color: selected ? primaryBlue : Colors.grey.shade700),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? primaryBlue : Colors.grey.shade700,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context, bool isLoggedIn) {
    return Drawer(
      child: ListView(
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(color: navy),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Image.asset(
                  'assets/logos/barangay_logo.webp',
                  height: 60,
                  errorBuilder: (c, e, s) =>
                      const Icon(Icons.image, color: Colors.white, size: 60),
                ),
                const SizedBox(height: 12),
                const Text(
                  'e-Barangay',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Text(
                  'Barangay 76-A, Bucana',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),

          // Home is only shown to guests.
          if (!isLoggedIn)
            ListTile(
              leading: const Icon(Icons.home),
              title: const Text('Home'),
              onTap: () {
                Navigator.pop(context);
                context.go('/');
              },
            ),

          ListTile(
            leading: const Icon(Icons.description),
            title: const Text('Services'),
            onTap: () {
              Navigator.pop(context);
              context.go('/services');
            },
          ),
          ListTile(
            leading: const Icon(Icons.campaign),
            title: const Text('Announcements'),
            onTap: () {
              Navigator.pop(context);
              context.go('/announcements');
            },
          ),

          // Dashboard is only shown to signed-in users.
          if (isLoggedIn)
            ListTile(
              leading: const Icon(Icons.dashboard),
              title: const Text('Dashboard'),
              onTap: () {
                Navigator.pop(context);
                context.go('/dashboard');
              },
            ),

          if (isLoggedIn)
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Sign out', style: TextStyle(color: Colors.red)),
              onTap: () async {
                Navigator.pop(context);
                await auth.signOut();
                if (context.mounted) context.go('/');
              },
            )
          else
            ListTile(
              leading: const Icon(Icons.login),
              title: const Text('Sign in'),
              onTap: () {
                Navigator.pop(context);
                context.go('/login');
              },
            ),
        ],
      ),
    );
  }
}