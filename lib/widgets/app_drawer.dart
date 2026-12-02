import 'package:flutter/material.dart';
import '../config/brand.dart';
import '../screens/home_screen.dart';
import '../screens/calendar_screen.dart';
import '../screens/outside_calendar_screen.dart';
import '../screens/abaeppeldienst_screen.dart';
import '../screens/bookings_screen.dart';
import '../screens/help_screen.dart';
import '../screens/login_screen.dart';
import '../services/api_service.dart';
import '../utils/app_feedback.dart';

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  void _logout(BuildContext context) async {
    await ApiService.logout();
    if (context.mounted) {
      // Use pushAndRemoveUntil to clear the entire navigation history on logout
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  // Helper method to navigate cleanly
  void _navigateTo(BuildContext context, Widget screen) {
    Navigator.pop(context); // Close the drawer first
    Navigator.pushReplacement( // Swap the current screen with the new one
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: Brand.primary,
        ),
      ),
    );
  }

  Widget _drawerItem({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -1),
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontSize: 15)),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => AppFeedback.dismissCurrent());
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Container(
              height: 124,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Center(child: Image.asset('assets/icon.png')),
            ),

            _sectionHeader('Übersicht'),
            _drawerItem(
              icon: Icons.dashboard,
              title: 'Dashboard',
              onTap: () => _navigateTo(context, const HomeScreen()),
            ),
            _drawerItem(
              icon: Icons.list_alt,
              title: 'Meine Buchungen',
              onTap: () => _navigateTo(context, const MyBookingsScreen()),
            ),

            const Divider(height: 12),

            _sectionHeader('Belegungspläne'),
            _drawerItem(
              icon: Icons.home,
              title: 'Reithalle',
              onTap: () => _navigateTo(context, const CalendarScreen()),
            ),
            _drawerItem(
              icon: Icons.sunny,
              title: 'Reitplatz',
              onTap: () => _navigateTo(context, const OutsideCalendarScreen()),
            ),
            _drawerItem(
              icon: Icons.cleaning_services_outlined,
              title: 'Abäppeldienst',
              onTap: () => _navigateTo(context, const AbaeppeldienstScreen()),
            ),

            const Divider(height: 12),

            _sectionHeader('Sonstiges'),
            _drawerItem(
              icon: Icons.help,
              title: 'Hilfe und Feedback',
              onTap: () => _navigateTo(context, const HelpScreen()),
            ),
            _drawerItem(
              icon: Icons.logout,
              title: 'Logout',
              onTap: () => _logout(context),
            ),
          ],
        ),
      ),
    );
  }
}