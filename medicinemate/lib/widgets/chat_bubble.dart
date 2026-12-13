import 'package:flutter/material.dart';

class ChatBubble extends StatelessWidget {
  final String message;
  final bool fromUser;
  final String? source;
  final VoidCallback? onLike;
  final VoidCallback? onDislike;

  const ChatBubble({
    super.key,
    required this.message,
    required this.fromUser,
    this.source,
    this.onLike,
    this.onDislike,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final bubbleColor = fromUser
        ? primary
        : Theme.of(context).colorScheme.primaryContainer
              .withValues(alpha: 0.45);

    return Align(
      alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!fromUser)
              const CircleAvatar(
                radius: 16,
                child: Icon(Icons.smart_toy_outlined, size: 18),
              ),
            if (!fromUser) const SizedBox(width: 8),
            Flexible(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 310),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: bubbleColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      style: TextStyle(
                        color: fromUser
                            ? Theme.of(context).colorScheme.onPrimary
                            : null,
                      ),
                    ),
                    if (source != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        source!,
                        style: TextStyle(
                          color: fromUser
                              ? Theme.of(context)
                                  .colorScheme
                                  .onPrimary
                                  .withValues(alpha: 0.7)
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                          fontSize: 11,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Like',
                            onPressed: onLike,
                            icon: const Icon(Icons.thumb_up_outlined, size: 16),
                            padding: const EdgeInsets.only(top: 6, right: 12),
                          ),
                          IconButton(
                            tooltip: 'Dislike',
                            onPressed: onDislike,
                            icon: const Icon(
                              Icons.thumb_down_outlined,
                              size: 16,
                            ),
                            padding: const EdgeInsets.only(top: 6),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
