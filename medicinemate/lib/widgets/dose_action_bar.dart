import 'dart:async';

import 'package:flutter/material.dart';

import '../models/dose_log.dart';
import '../providers/dose_provider.dart';

class DoseActionBar extends StatefulWidget {
  final DoseLog doseLog;
  final Future<DoseActionResult> Function(String) onTaken;
  final Future<DoseActionResult> Function(String) onSkipped;
  final Future<DoseActionResult> Function(String) onSnoozed;
  final Future<DoseActionResult> Function(String) onUndo;

  const DoseActionBar({
    super.key,
    required this.doseLog,
    required this.onTaken,
    required this.onSkipped,
    required this.onSnoozed,
    required this.onUndo,
  });

  @override
  State<DoseActionBar> createState() => _DoseActionBarState();
}

class _DoseActionBarState extends State<DoseActionBar> {
  bool _busy = false;

  bool get _actionable =>
      widget.doseLog.status == DoseStatus.upcoming ||
      widget.doseLog.status == DoseStatus.snoozed;

  Future<void> _act(
    Future<DoseActionResult> Function(String) action, {
    required String successMessage,
    bool undoable = false,
  }) async {
    if (_busy || !_actionable) return;
    setState(() => _busy = true);
    try {
      final result = await action(widget.doseLog.id);
      if (!mounted) return;
      switch (result) {
        case DoseActionResult.success:
        case DoseActionResult.reminderSyncFailed:
          final messenger = ScaffoldMessenger.maybeOf(context);
          if (messenger == null) return;
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                result == DoseActionResult.success
                    ? successMessage
                    : '$successMessage Reminder could not be updated.',
              ),
              duration: const Duration(seconds: 8),
              action: undoable
                  ? SnackBarAction(
                      label: 'UNDO',
                      onPressed: () => unawaited(_undo()),
                    )
                  : null,
            ),
          );
        case DoseActionResult.noStock:
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('No stock left for this medicine.')),
          );
        case DoseActionResult.unavailable:
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'This dose is no longer available. Refresh and retry.',
              ),
            ),
          );
        case DoseActionResult.alreadyHandled:
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('This dose has already been updated.'),
            ),
          );
      }
    } catch (error) {
      if (!mounted) return;
      debugPrint('Dose action failed (${error.runtimeType}).');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not update this dose. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    try {
      final result = await widget.onUndo(widget.doseLog.id);
      if (!mounted || result == DoseActionResult.success) return;
      if (result == DoseActionResult.reminderSyncFailed) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Dose restored, but its reminder could not be updated.',
            ),
          ),
        );
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('This dose can no longer be undone.')),
      );
    } catch (error) {
      if (!mounted) return;
      debugPrint('Undo dose action failed (${error.runtimeType}).');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not undo this dose. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: !_busy && _actionable
                ? () => _act(
                    widget.onTaken,
                    successMessage: 'Dose marked as taken.',
                    undoable: true,
                  )
                : null,
            icon: _busy
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_circle_outline),
            label: const Text('Taken'),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton(
            onPressed: !_busy && _actionable
                ? () => _act(
                    widget.onSkipped,
                    successMessage: 'Dose skipped.',
                    undoable: true,
                  )
                : null,
            child: const Text('Skip'),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: !_busy && _actionable
                ? () => _act(
                    widget.onSnoozed,
                    successMessage: 'Dose snoozed for 10 minutes.',
                  )
                : null,
            icon: const Icon(Icons.snooze, size: 17),
            label: const Text('Snooze'),
          ),
        ),
      ],
    );
  }
}
