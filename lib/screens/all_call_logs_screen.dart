import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../call_log_service.dart';
import '../call_model.dart';
import '../call_service.dart';
import '../call_screen.dart';
import '../video_call_screen.dart';

class AllCallLogsScreen extends StatefulWidget {
  const AllCallLogsScreen({super.key});

  @override
  State<AllCallLogsScreen> createState() => _AllCallLogsScreenState();
}

class _AllCallLogsScreenState extends State<AllCallLogsScreen> {
  final CallLogService _callLogService = CallLogService();
  final CallService _callService = CallService();

  // Data management
  List<CallLog> _allCallLogs = [];
  List<CallLog> _displayedLogs = []; // âœ… Separate display list

  // State
  bool _isLoading = true;
  String _filterType = 'all'; // all, video, audio
  String _searchQuery = '';

  // Pagination
  final int _pageSize = 20; // âœ… Load 20 items at a time instead of 500
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _loadAllCallLogs();
  }

  /// Load all call logs and initialize pagination
  Future<void> _loadAllCallLogs() async {
    setState(() => _isLoading = true);
    try {
      // âœ… Load with smaller limit for better performance
      final logs = await _callLogService.getAllCallLogs(limit: 200);
      if (!mounted) return;

      setState(() {
        _allCallLogs = logs;
        _currentPage = 0;
        _updateDisplayedLogs();
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading call logs: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Update displayed logs based on filter, search, and pagination
  void _updateDisplayedLogs() {
    var filtered = _allCallLogs;

    // Apply type filter
    if (_filterType == 'video') {
      filtered = filtered.where((log) => log.callType == 'video').toList();
    } else if (_filterType == 'audio') {
      filtered = filtered.where((log) => log.callType == 'audio').toList();
    }

    // Apply search filter
    if (_searchQuery.isNotEmpty) {
      filtered = filtered
          .where(
            (log) =>
                log.callerName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.callerEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()),
          )
          .toList();
    }

    // âœ… Apply pagination
    final startIndex = _currentPage * _pageSize;
    final endIndex = (startIndex + _pageSize).clamp(0, filtered.length);

    setState(() {
      _displayedLogs = filtered.sublist(
        startIndex,
        endIndex < filtered.length ? endIndex : filtered.length,
      );
    });
  }

  /// Get filtered logs count for pagination
  int get _totalFilteredCount {
    var filtered = _allCallLogs;

    if (_filterType == 'video') {
      filtered = filtered.where((log) => log.callType == 'video').toList();
    } else if (_filterType == 'audio') {
      filtered = filtered.where((log) => log.callType == 'audio').toList();
    }

    if (_searchQuery.isNotEmpty) {
      filtered = filtered
          .where(
            (log) =>
                log.callerName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.callerEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()),
          )
          .toList();
    }

    return filtered.length;
  }

  /// Get filtered logs for statistics
  List<CallLog> get _filteredLogs {
    var filtered = _allCallLogs;

    if (_filterType == 'video') {
      filtered = filtered.where((log) => log.callType == 'video').toList();
    } else if (_filterType == 'audio') {
      filtered = filtered.where((log) => log.callType == 'audio').toList();
    }

    if (_searchQuery.isNotEmpty) {
      filtered = filtered
          .where(
            (log) =>
                log.callerName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.callerEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverName
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()) ||
                log.receiverEmail
                    .toLowerCase()
                    .contains(_searchQuery.toLowerCase()),
          )
          .toList();
    }

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.blue,
        title: const Text(
          'All Call Logs',
          style: TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _loadAllCallLogs,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _allCallLogs.isEmpty
              ? _buildEmptyState()
              : Column(
                  children: [
                    // Search bar
                    _buildSearchBar(),

                    // Filter chips
                    _buildFilterChips(),

                    // Statistics
                    _buildStatisticsWidget(),

                    // Call logs list
                    Expanded(
                      child: _displayedLogs.isEmpty
                          ? Center(
                              child: Text(
                                'No calls found',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              itemCount: _displayedLogs.length,
                              itemBuilder: (context, index) {
                                return _buildCallLogTile(_displayedLogs[index]);
                              },
                            ),
                    ),

                    // Pagination controls
                    _buildPaginationControls(),
                  ],
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.phone_missed,
            size: 80,
            color: Colors.grey.shade300,
          ),
          const SizedBox(height: 16),
          Text(
            'No call logs found',
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue.shade50,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200),
        ),
      ),
      child: TextField(
        onChanged: (value) {
          setState(() {
            _searchQuery = value;
            _currentPage = 0; // Reset to first page
            _updateDisplayedLogs();
          });
        },
        decoration: InputDecoration(
          hintText: 'Search by name or email...',
          prefixIcon: const Icon(Icons.search, color: Colors.blue),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    setState(() {
                      _searchQuery = '';
                      _currentPage = 0;
                      _updateDisplayedLogs();
                    });
                  },
                )
              : null,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.blue, width: 2),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildFilterChip('All', 'all'),
            const SizedBox(width: 8),
            _buildFilterChip('Video', 'video'),
            const SizedBox(width: 8),
            _buildFilterChip('Audio', 'audio'),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final isSelected = _filterType == value;
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (selected) {
        setState(() {
          _filterType = value;
          _currentPage = 0; // Reset to first page
          _updateDisplayedLogs();
        });
      },
      selectedColor: Colors.blue,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : Colors.black,
      ),
    );
  }

  Widget _buildStatisticsWidget() {
    final stats = {
      'Total': _filteredLogs.length,
      'Duration': _formatTotalDuration(),
      'Video': _filteredLogs.where((log) => log.callType == 'video').length,
      'Audio': _filteredLogs.where((log) => log.callType == 'audio').length,
    };

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.blue.shade50, Colors.blue.shade100],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.blue.shade200),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: stats.entries.map((entry) {
              return Column(
                children: [
                  Text(
                    entry.value.toString(),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.key,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildPaginationControls() {
    final totalPages = (_totalFilteredCount / _pageSize).ceil();
    final currentPageDisplay = _currentPage + 1;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        border: Border(
          top: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Previous button
          ElevatedButton.icon(
            onPressed: _currentPage > 0
                ? () {
                    setState(() {
                      _currentPage--;
                      _updateDisplayedLogs();
                    });
                  }
                : null,
            icon: const Icon(Icons.arrow_back),
            label: const Text('Previous'),
          ),

          // Page info
          Text(
            'Page $currentPageDisplay of $totalPages',
            style: TextStyle(
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w500,
            ),
          ),

          // Next button
          ElevatedButton.icon(
            onPressed: currentPageDisplay < totalPages
                ? () {
                    setState(() {
                      _currentPage++;
                      _updateDisplayedLogs();
                    });
                  }
                : null,
            icon: const Icon(Icons.arrow_forward),
            label: const Text('Next'),
          ),
        ],
      ),
    );
  }

  Widget _buildCallLogTile(CallLog callLog) {
    final isCompleted = callLog.callStatus == 'completed';
    final statusLabel = _statusLabel(callLog);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 8,
        ),
        leading: _buildCallIcon(callLog),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${callLog.callerName} -> ${callLog.receiverName}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              '${callLog.callerEmail} -> ${callLog.receiverEmail}',
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        subtitle: Text(
          '${callLog.formattedDate} • ${callLog.formattedTime}',
          style: TextStyle(
            fontSize: 11,
            color: Colors.grey.shade600,
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              isCompleted ? callLog.formattedDuration : statusLabel,
              style: TextStyle(
                fontSize: 12,
                color: isCompleted ? Colors.black87 : Colors.red.shade600,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${callLog.direction.toUpperCase()} • ${callLog.callType.toUpperCase()}',
              style: TextStyle(
                fontSize: 10,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
        onTap: () => _showCallDetails(callLog),
      ),
    );
  }

  Widget _buildCallIcon(CallLog callLog) {
    final isMissed = callLog.callStatus == 'missed';
    final isOutgoing = callLog.direction == 'outgoing';
    final isCancelled = callLog.callStatus == 'cancelled' ||
        callLog.callStatus == 'cancelled_by_callback';
    final isRejected = callLog.callStatus == 'rejected';

    final color = isMissed
        ? Colors.red
        : (isCancelled
            ? Colors.grey
            : (isRejected ? Colors.orange : Colors.green));

    final IconData icon = isMissed
        ? (isOutgoing ? Icons.call_made : Icons.call_missed)
        : (isOutgoing ? Icons.call_made : Icons.call_received);

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.2),
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        color: color,
        size: 20,
      ),
    );
  }

  String _formatTotalDuration() {
    final totalSeconds =
        _filteredLogs.fold<int>(0, (total, log) => total + log.durationSeconds);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;

    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  void _showCallDetails(CallLog callLog) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Call Details'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildDetailRow(
                'Caller',
                '${callLog.callerName}\n${callLog.callerEmail}',
              ),
              _buildDetailRow(
                'Receiver',
                '${callLog.receiverName}\n${callLog.receiverEmail}',
              ),
              _buildDetailRow('Date', callLog.formattedDate),
              _buildDetailRow('Time', callLog.formattedTime),
              _buildDetailRow('Duration', callLog.formattedDuration),
              _buildDetailRow('Type', callLog.callType.toUpperCase()),
              _buildDetailRow('Direction', callLog.direction),
              _buildDetailRow('Status', callLog.callStatus),
            ],
          ),
        ),
        actions: [
          if (callLog.callStatus == 'missed' && callLog.direction == 'incoming')
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(context);
                await _callBack(callLog);
              },
              child: const Text('Call back'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(CallLog callLog) {
    switch (callLog.callStatus) {
      case 'missed':
        return callLog.direction == 'outgoing' ? 'Outgoing missed' : 'Missed';
      case 'completed':
        return callLog.direction == 'outgoing'
            ? 'Outgoing answered'
            : 'Incoming answered';
      case 'cancelled':
        return 'Cancelled';
      case 'cancelled_by_callback':
        return 'Handled by callback';
      case 'rejected':
        return 'Rejected';
      default:
        return callLog.callStatus;
    }
  }

  Future<void> _callBack(CallLog callLog) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    try {
      await _callLogService.markLatestMissedAsCancelledByCallback(
        currentUserId: currentUser.uid,
        otherUserId: callLog.callerId,
      );

      final callId = await _callService.createCall(
        callLog.callerId,
        callLog.callerEmail,
        callType: callLog.callType,
      );

      await FirebaseFirestore.instance.collection('calls').doc(callId).update({
        'callerName': currentUser.displayName ?? 'User',
        'receiverName': callLog.callerName,
        'callType': callLog.callType,
      }).catchError((_) {});

      if (!mounted) return;

      if (callLog.callType == 'video') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => VideoCallScreen(
              callId: callId,
              isCaller: true,
              callerId: currentUser.uid,
              calleeId: callLog.callerId,
            ),
          ),
        );
      } else {
        await Navigator.push(
          context,
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => CallScreen(
              callId: callId,
              isCaller: true,
            ),
          ),
        );
      }

      await _loadAllCallLogs();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to call back: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}
