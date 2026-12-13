import 'package:flutter/material.dart';

import '../widgets/chat_bubble.dart';
import '../widgets/preview_feature_banner.dart';

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [
    const _ChatMessage(text: "What does 'after food' mean?", fromUser: true),
    const _ChatMessage(
      text: 'It means you should take the medicine after eating a meal, usually within 30 minutes. This helps reduce stomach upset.',
      fromUser: false,
      source: 'Source: General medication guide',
    ),
    const _ChatMessage(
      text: 'Can I take Panadol with Vitamin D?',
      fromUser: true,
    ),
    const _ChatMessage(
      text: 'These are generally not known to interact, but ask your doctor or pharmacist to be sure.',
      fromUser: false,
    ),
  ];

  final List<String> _suggestions = [
    "What does 'after food' mean?",
    'What if I miss a dose?',
    'How should I store medicines?',
    'What is a refill?',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _addMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _messages.add(_ChatMessage(text: trimmed, fromUser: true));
      _messages.add(
        const _ChatMessage(
          text: 'This is a demo answer. Please ask your doctor or pharmacist for personal advice.',
          fromUser: false,
        ),
      );
      _controller.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.smart_toy_outlined),
            SizedBox(width: 8),
            Text('AI Assistant'),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _messages.clear()),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear chat',
          ),
        ],
      ),
      body: Column(
        children: [
          const PreviewFeatureBanner(),
          const Card(
            margin: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: ListTile(
              leading: Icon(Icons.info_outline, color: Colors.teal),
              title: Text(
                'Demo only: this assistant gives sample answers, not live AI responses.',
              ),
              subtitle: Text(
                'It cannot diagnose, prescribe or change your doses.',
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                return ChatBubble(
                  message: message.text,
                  fromUser: message.fromUser,
                  source: message.source,
                );
              },
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: _suggestions
                  .map(
                    (suggestion) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(suggestion),
                        onPressed: () => _addMessage(suggestion),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _addMessage,
                      decoration: const InputDecoration(
                        hintText: 'Ask a general question...',
                        prefixIcon: Icon(Icons.mic_none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: IconButton(
                      onPressed: () => _addMessage(_controller.text),
                      color: Colors.white,
                      icon: const Icon(Icons.send),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Not a substitute for professional medical advice.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatMessage {
  final String text;
  final bool fromUser;
  final String? source;

  const _ChatMessage({required this.text, required this.fromUser, this.source});
}
