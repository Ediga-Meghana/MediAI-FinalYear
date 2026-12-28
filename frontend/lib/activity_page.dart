import 'package:flutter/material.dart';
import 'api.dart';

class ActivityPage extends StatefulWidget {
  final Api api;

  const ActivityPage({
    super.key,
    required this.api,
  });

  @override
  State<ActivityPage> createState() =>
      _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  List<Map<String, dynamic>> events = [];

  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  // ================= LOAD ACTIVITY =================

  Future<void> load() async {
    final token = widget.api.token;

    if (!mounted) return;

    setState(() {
      loading = true;
      error = null;
      events = [];
    });

    try {
      final result = await widget.api.request(
        'GET',
        '/activity',
      );

      if (!mounted || token != widget.api.token) {
        return;
      }

      if (result is! List) {
        throw StateError('Invalid activity response.');
      }

      setState(() {
        events = result
            .map((item) =>
                Map<String, dynamic>.from(item))
            .toList();
      });
    } catch (e) {
      if (mounted && token == widget.api.token) {
        setState(() {
          events = [];
          error = e.toString();
        });
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  // ================= ACTIVITY LABELS =================

  String eventLabel(String type) {
    switch (type) {
      case 'LOGIN_SUCCESS':
        return 'Successful login';

      case 'ACCOUNT_CREATED':
        return 'Account created';

      case 'MEDICATION_ADDED':
        return 'Medication added';

      case 'MEDICATION_REMOVED':
        return 'Medication archived';

      case 'DOSE_RECORDED':
        return 'Medication confirmation recorded';

      case 'OFFLINE_CONFIRMATION_SYNCED':
        return 'Offline confirmation synchronized';

      case 'CAREGIVER_CONNECTED':
        return 'Caregiver connection established';

      case 'CAREGIVER_REMOVED':
        return 'Caregiver connection removed';

      default:
        return 'Account activity';
    }
  }

  // ================= ACTIVITY ICONS =================

  IconData eventIcon(String type) {
    switch (type) {
      case 'LOGIN_SUCCESS':
        return Icons.login_rounded;

      case 'ACCOUNT_CREATED':
        return Icons.person_add_outlined;

      case 'MEDICATION_ADDED':
      case 'MEDICATION_REMOVED':
        return Icons.medication_outlined;

      case 'DOSE_RECORDED':
        return Icons.check_circle_outline;

      case 'OFFLINE_CONFIRMATION_SYNCED':
        return Icons.sync_rounded;

      case 'CAREGIVER_CONNECTED':
      case 'CAREGIVER_REMOVED':
        return Icons.people_outline;

      default:
        return Icons.history;
    }
  }

  // ================= FORMAT DATE AND TIME =================

  String formatTime(dynamic value) {
    final parsed = DateTime.tryParse(
      value?.toString() ?? '',
    );

    if (parsed == null) {
      return 'Time unavailable';
    }

    final date = parsed.toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );

    String two(int n) =>
        n.toString().padLeft(2, '0');

    final hour = date.hour % 12 == 0
        ? 12
        : date.hour % 12;

    final period =
        date.hour >= 12 ? 'PM' : 'AM';

    return '${two(date.day)}/'
        '${two(date.month)}/${date.year}'
        ' · $hour:${two(date.minute)} $period IST';
  }

  // ================= ACTIVITY CARD =================

  Widget activityCard(
    Map<String, dynamic> event,
  ) {
    final type =
        event['eventType']?.toString() ?? '';

    const color = Color(0xFF087F84);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor:
                  color.withValues(alpha: 0.10),
              child: Icon(
                eventIcon(type),
                color: color,
              ),
            ),

            const SizedBox(width: 14),

            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    eventLabel(type),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    formatTime(event['occurredAt']),
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF526B73),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ================= MAIN INTERFACE =================

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics:
            const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Activity History',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: Color(0xFF163A48),
            ),
          ),

          const SizedBox(height: 8),

          const Text(
            'Recent activity from your account.',
          ),

          const SizedBox(height: 20),

          if (loading)
            const LinearProgressIndicator(),

          if (error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.red,
                      size: 32,
                    ),

                    const SizedBox(height: 12),

                    Text(error!),

                    TextButton(
                      onPressed: loading ? null : load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),

          if (!loading &&
              error == null &&
              events.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No activity recorded yet.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),

          if (!loading && error == null)
            for (final event in events)
              activityCard(event),

          if (events.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Showing up to 100 recent activities.',
                style: TextStyle(fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}