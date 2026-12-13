import 'package:flutter/material.dart';

class PreviewFeatureBanner extends StatelessWidget {
  final bool sampleData;

  const PreviewFeatureBanner({super.key, this.sampleData = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          Chip(
            avatar: Icon(
              Icons.info_outline,
              size: 18,
              color: colorScheme.primary,
            ),
            label: const Text('Preview feature: coming soon'),
            backgroundColor: colorScheme.secondaryContainer,
            side: BorderSide.none,
            visualDensity: VisualDensity.compact,
          ),
          if (sampleData)
            Chip(
              label: const Text('Sample data'),
              backgroundColor: colorScheme.surfaceContainerHighest,
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
