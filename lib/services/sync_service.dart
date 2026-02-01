import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:committee_app/core/models/committee.dart';
import 'package:committee_app/core/models/member.dart';
import 'package:committee_app/core/models/payment.dart';
import 'package:committee_app/services/database_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

class SyncService {
  final FirebaseFirestore _firestore;
  final DatabaseService _dbService;

  // Cache last sync times to avoid redundant syncs
  static final Map<String, DateTime> _lastMemberSync = {};
  static final Map<String, DateTime> _lastPaymentSync = {};
  static const Duration _syncCooldown = Duration(minutes: 5);

  SyncService({
    FirebaseFirestore? firestore,
    DatabaseService? dbService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _dbService = dbService ?? DatabaseService();

  // Collection names
  static const String committeesCollection = 'committees';
  static const String membersCollection = 'members';
  static const String paymentsCollection = 'payments';

  // Check if online
  Future<bool> isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return result != ConnectivityResult.none;
  }

  // ============ SYNC ALL DATA ============

  Future<SyncResult> syncAll(String hostId) async {
    if (!await isOnline()) {
      return SyncResult(success: false, message: 'No internet connection');
    }

    try {
      var uploaded = 0;
      var downloaded = 0;

      // Sync committees first (must complete before members/payments)
      final committeesResult = await syncCommittees(hostId);
      uploaded += committeesResult.uploaded;
      downloaded += committeesResult.downloaded;

      // Get all committees to sync
      final committees = _dbService.getHostedCommittees(hostId);

      // Sync all members and payments in PARALLEL for speed
      final futures = <Future<SyncCounts>>[];
      for (final committee in committees) {
        futures.add(syncMembers(committee.id));
        futures.add(syncPayments(committee.id));
      }

      // Wait for all parallel syncs to complete
      final results = await Future.wait(futures);
      for (final result in results) {
        uploaded += result.uploaded;
        downloaded += result.downloaded;
      }

      return SyncResult(
        success: true,
        message: 'Sync complete!',
        uploaded: uploaded,
        downloaded: downloaded,
      );
    } catch (e) {
      return SyncResult(success: false, message: 'Sync failed: $e');
    }
  }

  // ============ COMMITTEE SYNC ============

  Future<SyncCounts> syncCommittees(String hostId) async {
    var uploaded = 0;
    var downloaded = 0;

    // Upload local committees to Firestore using batch (faster)
    final localCommittees = _dbService.getHostedCommittees(hostId);
    if (localCommittees.isNotEmpty) {
      final batch = _firestore.batch();
      for (final committee in localCommittees) {
        final docRef =
            _firestore.collection(committeesCollection).doc(committee.id);
        batch.set(docRef, committee.toJson());
        uploaded++;
      }
      await batch.commit();
    }

    // Download committees from Firestore
    final snapshot = await _firestore
        .collection(committeesCollection)
        .where('hostId', isEqualTo: hostId)
        .get();

    for (final doc in snapshot.docs) {
      final cloudCommittee = Committee.fromJson(doc.data());
      final localCommittee = _dbService.getCommitteeById(cloudCommittee.id);

      // If cloud is newer or doesn't exist locally, save it
      if (localCommittee == null ||
          cloudCommittee.createdAt.isAfter(localCommittee.createdAt)) {
        await _dbService.saveCommittee(cloudCommittee);
        downloaded++;
      }
    }

    return SyncCounts(uploaded: uploaded, downloaded: downloaded);
  }

  // ============ MEMBER SYNC ============

  Future<SyncCounts> syncMembers(String committeeId,
      {bool forceSync = false}) async {
    // Check if we synced recently (skip if within cooldown)
    if (!forceSync && _lastMemberSync.containsKey(committeeId)) {
      final timeSinceLastSync =
          DateTime.now().difference(_lastMemberSync[committeeId]!);
      if (timeSinceLastSync < _syncCooldown) {
        return SyncCounts(uploaded: 0, downloaded: 0);
      }
    }

    var uploaded = 0;
    var downloaded = 0;

    // Skip upload if no local members (optimization)
    final localMembers = _dbService.getMembersByCommittee(committeeId);
    if (localMembers.isNotEmpty) {
      final batch = _firestore.batch();
      for (final member in localMembers) {
        final docRef = _firestore.collection(membersCollection).doc(member.id);
        batch.set(docRef, member.toJson());
        uploaded++;
      }
      await batch.commit();
    }

    // Download members from Firestore
    final snapshot = await _firestore
        .collection(membersCollection)
        .where('committeeId', isEqualTo: committeeId)
        .get();

    for (final doc in snapshot.docs) {
      final cloudMember = Member.fromJson(doc.data());
      final localMember = _dbService.getMemberById(cloudMember.id);

      // Check if cloud is newer - compare payout status
      var shouldDownload = false;

      if (localMember == null) {
        shouldDownload = true;
      } else {
        // Compare userId changes
        if (cloudMember.userId != localMember.userId) {
          shouldDownload = true;
        }

        // Compare payout status
        if (cloudMember.hasReceivedPayout != localMember.hasReceivedPayout) {
          // Payout status differs - use timestamps to decide
          if (cloudMember.payoutDate != null &&
              localMember.payoutDate != null) {
            // Both have dates - take newer
            shouldDownload =
                cloudMember.payoutDate!.isAfter(localMember.payoutDate!);
          } else if (cloudMember.payoutDate != null &&
              localMember.payoutDate == null) {
            // Cloud has payout, local doesn't - cloud marked payout
            shouldDownload = true;
          } else if (cloudMember.payoutDate == null &&
              localMember.payoutDate != null) {
            // Cloud was REVERTED - download the reverted state
            shouldDownload = true;
          } else {
            // Both null - compare hasReceivedPayout directly
            shouldDownload =
                cloudMember.hasReceivedPayout != localMember.hasReceivedPayout;
          }
        }
        // Also check for payoutOrder changes
        if (cloudMember.payoutOrder != localMember.payoutOrder) {
          shouldDownload = true;
        }
        // Also check for name/phone changes
        if (cloudMember.name != localMember.name ||
            cloudMember.phone != localMember.phone) {
          shouldDownload = true;
        }
      }

      if (shouldDownload) {
        await _dbService.saveMember(cloudMember);
        downloaded++;
      }
    }

    // Update last sync time
    _lastMemberSync[committeeId] = DateTime.now();

    return SyncCounts(uploaded: uploaded, downloaded: downloaded);
  }

  // ============ PAYMENT SYNC ============

  Future<SyncCounts> syncPayments(String committeeId,
      {bool forceSync = false}) async {
    // Check if we synced recently (skip if within cooldown)
    if (!forceSync && _lastPaymentSync.containsKey(committeeId)) {
      final timeSinceLastSync =
          DateTime.now().difference(_lastPaymentSync[committeeId]!);
      if (timeSinceLastSync < _syncCooldown) {
        return SyncCounts(uploaded: 0, downloaded: 0);
      }
    }

    var uploaded = 0;
    var downloaded = 0;

    // Upload local payments to Firestore
    final localPayments = _dbService.getPaymentsByCommittee(committeeId);
    print('💾 Found ${localPayments.length} local payments to upload');

    if (localPayments.isEmpty) {
      print('⚠️ No local payments to upload');
    }

    if (localPayments.isNotEmpty) {
      // Firebase batch limit is 500, so chunk if needed
      final chunks = <List<dynamic>>[];
      for (var i = 0; i < localPayments.length; i += 500) {
        chunks.add(localPayments.skip(i).take(500).toList());
      }

      for (final chunk in chunks) {
        final batch = _firestore.batch();
        for (final payment in chunk) {
          final docRef =
              _firestore.collection(paymentsCollection).doc(payment.id);
          batch.set(docRef, payment.toJson());
          uploaded++;
        }
        try {
          await batch.commit();
          print('✅ Uploaded ${chunk.length} payments to Firebase');
        } catch (e) {
          print('❌ ❌ ❌ FIREBASE UPLOAD FAILED ❌ ❌ ❌');
          print('Error: $e');
          print('This usually means:');
          print('1. Firestore security rules are blocking writes');
          print('2. User is not authenticated');
          print('3. Network/connection issue');
          rethrow;
        }
      }
    }

    // Download payments from Firestore
    print('📥 Downloading payments from Firebase...');
    final snapshot = await _firestore
        .collection(paymentsCollection)
        .where('committeeId', isEqualTo: committeeId)
        .get();

    print('📦 Found ${snapshot.docs.length} payments in Firebase');

    for (final doc in snapshot.docs) {
      final cloudPayment = Payment.fromJson(doc.data());
      final existingPayment = _dbService.getPayment(
        cloudPayment.memberId,
        cloudPayment.date,
      );

      var shouldDownload = false;

      if (existingPayment == null) {
        shouldDownload = true;
        print('⬇️ New payment from cloud: ${doc.id}');
      } else if (cloudPayment.isPaid != existingPayment.isPaid) {
        // Payment status changed - compare timestamps
        if (cloudPayment.markedAt != null && existingPayment.markedAt != null) {
          shouldDownload =
              cloudPayment.markedAt!.isAfter(existingPayment.markedAt!);
          if (shouldDownload) {
            print(
                '⬇️ Cloud payment is newer: ${doc.id} (cloud: ${cloudPayment.markedAt}, local: ${existingPayment.markedAt})');
          } else {
            print('⏭️ Local payment is newer: ${doc.id}, keeping local');
          }
        } else if (cloudPayment.markedAt != null) {
          shouldDownload = true;
          print('⬇️ Cloud has timestamp, local does not: ${doc.id}');
        }
      } else if (cloudPayment.markedAt != null &&
          existingPayment.markedAt != null) {
        // Same status but check if cloud is newer
        shouldDownload =
            cloudPayment.markedAt!.isAfter(existingPayment.markedAt!);
      }

      if (shouldDownload) {
        await _dbService.savePayment(cloudPayment);
        downloaded++;
      }
    }

    // Update last sync time
    _lastPaymentSync[committeeId] = DateTime.now();

    return SyncCounts(uploaded: uploaded, downloaded: downloaded);
  }

  // ============ DELETE FROM CLOUD ============

  Future<bool> deleteCommitteeFromCloud(String committeeId) async {
    if (!await isOnline()) return false;

    try {
      // Delete committee document
      await _firestore
          .collection(committeesCollection)
          .doc(committeeId)
          .delete();

      // Delete all members of this committee
      final membersSnapshot = await _firestore
          .collection(membersCollection)
          .where('committeeId', isEqualTo: committeeId)
          .get();
      for (final doc in membersSnapshot.docs) {
        await doc.reference.delete();
      }

      // Delete all payments of this committee
      final paymentsSnapshot = await _firestore
          .collection(paymentsCollection)
          .where('committeeId', isEqualTo: committeeId)
          .get();
      for (final doc in paymentsSnapshot.docs) {
        await doc.reference.delete();
      }

      print('Successfully deleted committee $committeeId from cloud');
      return true;
    } catch (e) {
      print('Error deleting committee from cloud: $e');
      return false;
    }
  }

  /// Delete a single member from Firestore
  Future<bool> deleteMemberFromCloud(String memberId) async {
    if (!await isOnline()) return false;

    try {
      await _firestore.collection(membersCollection).doc(memberId).delete();

      // Also delete related payments for this member
      final paymentsSnapshot = await _firestore
          .collection(paymentsCollection)
          .where('memberId', isEqualTo: memberId)
          .get();
      for (final doc in paymentsSnapshot.docs) {
        await doc.reference.delete();
      }

      print('Successfully deleted member $memberId from cloud');
      return true;
    } catch (e) {
      print('Error deleting member from cloud: $e');
      return false;
    }
  }

  // ============ VIEWER SYNC ============

  Future<Committee?> syncCommitteeByCode(String code) async {
    if (!await isOnline()) return null;

    try {
      // 1. Fetch Committee
      final snapshot = await _firestore
          .collection(committeesCollection)
          .where('code', isEqualTo: code)
          .limit(1)
          .get();

      if (snapshot.docs.isEmpty) return null;

      final committee = Committee.fromJson(snapshot.docs.first.data());
      await _dbService.saveCommittee(committee);

      // 2. Sync Members
      await syncMembers(committee.id);

      // 3. Sync Payments
      await syncPayments(committee.id);

      return committee;
    } catch (e) {
      print('Viewer sync error: $e');
      return null;
    }
  }
}

class SyncResult {
  final bool success;
  final String message;
  final int uploaded;
  final int downloaded;

  SyncResult({
    required this.success,
    required this.message,
    this.uploaded = 0,
    this.downloaded = 0,
  });
}

class SyncCounts {
  final int uploaded;
  final int downloaded;

  SyncCounts({this.uploaded = 0, this.downloaded = 0});
}
