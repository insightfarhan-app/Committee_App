import 'dart:async';

import 'package:committee_app/core/models/committee.dart';
import 'package:committee_app/core/providers/service_providers.dart';
import 'package:committee_app/core/theme/app_theme.dart';
import 'package:committee_app/l10n/app_localizations.dart';
import 'package:committee_app/screens/home_screen.dart';
import 'package:committee_app/screens/host/about_screen.dart';
import 'package:committee_app/screens/host/committee_detail_screen.dart';
import 'package:committee_app/screens/host/contact_screen.dart';
import 'package:committee_app/screens/host/create_committee_screen.dart';
import 'package:committee_app/screens/host/privacy_policy_screen.dart';
import 'package:committee_app/screens/host/profile_screen.dart';
import 'package:committee_app/screens/host/terms_screen.dart';
import 'package:committee_app/screens/settings_screen.dart';
import 'package:committee_app/screens/viewer/join_committee_screen.dart';
import 'package:committee_app/services/realtime_sync_service.dart';
import 'package:committee_app/services/toast_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

class HostDashboardScreen extends ConsumerStatefulWidget {
  const HostDashboardScreen({super.key});

  @override
  ConsumerState<HostDashboardScreen> createState() =>
      _HostDashboardScreenState();
}

class _HostDashboardScreenState extends ConsumerState<HostDashboardScreen>
    with SingleTickerProviderStateMixin {
  List<Committee> _activeCommittees = [];
  List<Committee> _archivedCommittees = [];
  bool _isSyncing = false;
  late TabController _tabController;
  Timer? _emailVerificationTimer;
  late RealtimeSyncService _realtimeSyncService;

  @override
  void initState() {
    super.initState();
    _realtimeSyncService = ref.read(realtimeSyncServiceProvider);
    _tabController = TabController(length: 2, vsync: this);
    _loadCommittees();

    final userId = ref.read(authServiceProvider).currentUser?.uid ?? '';
    if (userId.isNotEmpty) {
      final realtimeService = ref.read(realtimeSyncServiceProvider);
      realtimeService.addListener(_loadCommittees);
      realtimeService.startListening(userId);
    }

    _syncDataSilent();

    _startEmailVerificationCheck();
  }

  void _startEmailVerificationCheck() {
    final authService = ref.read(authServiceProvider);
    final user = authService.currentUser;
    if (user != null && !user.emailVerified) {
      _emailVerificationTimer = Timer.periodic(const Duration(seconds: 3), (
        timer,
      ) async {
        await authService.reloadUser();
        if (authService.isEmailVerified) {
          timer.cancel();
          if (mounted) {
            setState(() {});
            ToastService.success(
                context, AppLocalizations.of(context)!.emailVerifiedSuccess);
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _emailVerificationTimer?.cancel();
    _realtimeSyncService.removeListener(_loadCommittees);
    _realtimeSyncService.stopListening();
    _tabController.dispose();
    super.dispose();
  }

  void _loadCommittees() {
    if (!mounted) return;
    final userId = ref.read(authServiceProvider).currentUser?.uid ?? '';
    final all = ref.read(databaseServiceProvider).getHostedCommittees(userId);
    setState(() {
      _activeCommittees = all.where((c) => !c.isArchived).toList();
      _archivedCommittees = all.where((c) => c.isArchived).toList();
    });
  }

  Future<void> _syncDataSilent() async {
    if (_isSyncing) return;

    setState(() {
      _isSyncing = true;
    });

    final hostId = ref.read(authServiceProvider).currentUser?.uid ?? '';
    final result = await ref.read(syncServiceProvider).syncAll(hostId);

    if (mounted) {
      setState(() {
        _isSyncing = false;
      });

      if (result.success) {
        _loadCommittees();
      }
    }
  }

  Future<void> _syncData() async {
    if (_isSyncing) return;

    setState(() {
      _isSyncing = true;
    });

    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final hostId = ref.read(authServiceProvider).currentUser?.uid ?? '';
    final result = await ref.read(syncServiceProvider).syncAll(hostId);

    if (mounted) {
      setState(() {
        _isSyncing = false;
      });

      if (!result.success) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.cloud_off, color: Colors.white, size: 20),
                const SizedBox(width: 12),
                Text(result.message),
              ],
            ),
            backgroundColor: AppTheme.errorColor,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }

      if (result.success) {
        _loadCommittees();
      }
    }
  }

  Future<void> _logout() async {
    await ref.read(authServiceProvider).signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const HomeScreen()),
        (route) => false,
      );
    }
  }

  void _showArchivedSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).bottomSheetTheme.backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.archive, color: AppTheme.primaryColor),
                const SizedBox(width: 12),
                Text(
                  AppLocalizations.of(context)!.archivedKametis,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_archivedCommittees.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    AppLocalizations.of(context)!.noArchivedKametis,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              ...(_archivedCommittees
                  .map(
                    (committee) => ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(Icons.group,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      title: Text(
                        committee.name,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface),
                      ),
                      subtitle: Text(
                        'Archived on ${committee.archivedAt != null ? "${committee.archivedAt!.day}/${committee.archivedAt!.month}/${committee.archivedAt!.year}" : "Unknown"}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          await ref
                              .read(autoSyncServiceProvider)
                              .unarchiveCommittee(
                                committee,
                              );
                          _loadCommittees();
                          if (mounted) Navigator.pop(context);
                        },
                        child: Text(AppLocalizations.of(context)!.restore),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => CommitteeDetailScreen(
                              committee: committee,
                            ),
                          ),
                        );
                      },
                    ),
                  )
                  .toList()),
          ],
        ),
      ),
    );
  }

  Future<void> _archiveCommittee(Committee committee) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).dialogBackgroundColor,
        title: Text(AppLocalizations.of(context)!.archiveKametiTitle),
        content: Text(
          AppLocalizations.of(context)!.archiveKametiContent(committee.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
            ),
            child: Text(AppLocalizations.of(context)!.archive),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await ref.read(autoSyncServiceProvider).archiveCommittee(committee);
      _loadCommittees();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                AppLocalizations.of(context)!.kametiArchived(committee.name)),
            action: SnackBarAction(
              label: AppLocalizations.of(context)!.undo,
              onPressed: () async {
                await ref
                    .read(autoSyncServiceProvider)
                    .unarchiveCommittee(committee);
                _loadCommittees();
              },
            ),
          ),
        );
      }
    }
  }

  Future<void> _deleteCommittee(Committee committee) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).dialogBackgroundColor,
        title: Text(AppLocalizations.of(context)!.deleteKametiTitle),
        content: Text(
          AppLocalizations.of(context)!.deleteKametiContent(committee.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorColor,
            ),
            child: Text(AppLocalizations.of(context)!.delete),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final hostId = ref.read(authServiceProvider).currentUser?.uid ?? '';
      await ref
          .read(autoSyncServiceProvider)
          .deleteCommittee(committee.id, hostId);
      _loadCommittees();
      if (mounted) {
        ToastService.error(context,
            AppLocalizations.of(context)!.kametiDeleted(committee.name));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.read(authServiceProvider).currentUser;
    final displayName =
        user?.displayName ?? user?.email?.split('@')[0] ?? 'Host';

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)!.myKametis),
          automaticallyImplyLeading: false,
          backgroundColor: Theme.of(context).appBarTheme.backgroundColor,
          elevation: 0,
          titleTextStyle: GoogleFonts.inter(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
          leading: Builder(
            builder: (context) => IconButton(
              icon: Icon(Icons.menu,
                  color: Theme.of(context).colorScheme.onSurface),
              tooltip: 'Menu',
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
        ),
        drawer: _buildDrawer(context),
        body: RefreshIndicator(
          onRefresh: _syncData,
          color: AppTheme.primaryColor,
          backgroundColor: Colors.white,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 80),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (user != null && !user.emailVerified)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.warningColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.warningColor.withOpacity(0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.email_outlined,
                        color: AppTheme.warningColor,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context)!.verifyEmail,
                              style: const TextStyle(
                                color: AppTheme.warningColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              AppLocalizations.of(context)!.checkInbox,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await ref
                              .read(authServiceProvider)
                              .sendEmailVerification();
                          if (mounted) {
                            ToastService.success(
                              context,
                              'Verification email sent!',
                            );
                          }
                        },
                        child: Text(
                          AppLocalizations.of(context)!.resend,
                          style: const TextStyle(color: AppTheme.warningColor),
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                margin: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppTheme.primaryColor, AppTheme.primaryDark],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primaryColor.withOpacity(0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$displayName!',
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_activeCommittees.length} ${AppLocalizations.of(context)!.activeKametis}',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const JoinCommitteeScreen(),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border:
                            Border.all(color: Theme.of(context).dividerColor),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppTheme.secondaryColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.receipt_long_rounded,
                              color: AppTheme.secondaryColor,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  AppLocalizations.of(context)!.joinedAKameti,
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  AppLocalizations.of(context)!
                                      .viewKametiPayments,
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.grey,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      AppLocalizations.of(context)!.yourHostedKametis,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    if (_archivedCommittees.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => _showArchivedSheet(),
                        icon: const Icon(Icons.archive_outlined, size: 18),
                        label: Text(
                            '${AppLocalizations.of(context)!.archivedSection} (${_archivedCommittees.length})'),
                        style: TextButton.styleFrom(
                          foregroundColor:
                              Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (_activeCommittees.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: _buildEmptyState(),
                )
              else
                ..._activeCommittees.map(
                  (committee) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _buildCommitteeCard(committee),
                  ),
                ),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            final result = await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const CreateCommitteeScreen(),
              ),
            );
            if (result == true) {
              _loadCommittees();
            }
          },
          icon: const Icon(Icons.add),
          label: Text(AppLocalizations.of(context)!.newCommittee),
          backgroundColor: AppTheme.primaryColor,
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    final user = ref.read(authServiceProvider).currentUser;
    final displayName =
        user?.displayName ?? user?.email?.split('@')[0] ?? 'Guest';
    final email = user?.email ?? 'Anonymous User';

    return Drawer(
      backgroundColor: Theme.of(context).drawerTheme.backgroundColor,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppTheme.primaryColor, AppTheme.primaryDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                user?.photoURL != null && user!.photoURL!.isNotEmpty
                    ? CircleAvatar(
                        radius: 30,
                        backgroundImage: NetworkImage(user.photoURL!),
                        backgroundColor: Colors.white.withAlpha(51),
                        onBackgroundImageError: (_, __) {},
                      )
                    : Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(51),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.person,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                const SizedBox(height: 12),
                Text(
                  displayName,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  email,
                  style: GoogleFonts.inter(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
          ListTile(
            leading: Icon(Icons.person_outline,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.profile,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ProfileScreen()),
              );
            },
          ),
          const Divider(),
          ListTile(
            leading: Icon(Icons.info_outline,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.about,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const AboutScreen()),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.settings_outlined,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.settings,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const SettingsScreen()),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.article_outlined,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.termsConditions,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const TermsScreen()),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.privacy_tip_outlined,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.privacyPolicy,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const PrivacyPolicyScreen(),
                ),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.mail_outline,
                color: Theme.of(context).colorScheme.onSurface),
            title: Text(
              AppLocalizations.of(context)!.contactUs,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ContactScreen()),
              );
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: Text(
              AppLocalizations.of(context)!.logout,
              style: const TextStyle(color: Colors.redAccent),
            ),
            onTap: () async {
              Navigator.pop(context);
              await _logout();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.group_off_outlined, size: 80, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text(
            AppLocalizations.of(context)!.noCommitteesYet,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: Colors.grey[600],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            AppLocalizations.of(context)!.createFirstCommittee,
            style: GoogleFonts.inter(fontSize: 14, color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }

  Widget _buildCommitteeCard(Committee committee) {
    final members =
        ref.read(databaseServiceProvider).getMembersByCommittee(committee.id);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shadowColor: Colors.black12,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => CommitteeDetailScreen(committee: committee),
            ),
          );
          _loadCommittees();
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.group_rounded,
                  color: AppTheme.primaryColor,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      committee.name,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${members.length} members • ${committee.frequency}',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: Colors.grey[600],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.secondaryColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Code: ${committee.code}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.secondaryColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: Colors.grey),
                color: Colors.white,
                onSelected: (value) {
                  if (value == 'archive') {
                    _archiveCommittee(committee);
                  } else if (value == 'delete') {
                    _deleteCommittee(committee);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'archive',
                    child: Row(
                      children: [
                        Icon(
                          Icons.archive_outlined,
                          size: 20,
                          color: Colors.black87,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Archive',
                          style: TextStyle(color: Colors.black87),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete_outline,
                          size: 20,
                          color: Colors.red,
                        ),
                        SizedBox(width: 8),
                        Text('Delete', style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
