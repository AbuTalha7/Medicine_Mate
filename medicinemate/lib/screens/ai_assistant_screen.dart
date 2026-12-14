import 'package:flutter/material.dart';

import '../providers/ai_assistant_provider.dart';
import '../services/ai_assistant_service.dart';
import '../widgets/chat_bubble.dart';

class AiAssistantScreen extends StatefulWidget {
  final AiAssistantProvider? provider;

  const AiAssistantScreen({super.key, this.provider});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final AiAssistantProvider _provider =
      widget.provider ??
      AiAssistantProvider(service: const LocalMedicineMateSupportService());
  final List<_ChatMessage> _messages = [
    const _ChatMessage(
      text: 'I can answer verified MedicineMate app-support questions. Clinical medication questions require a secure backend and are not answered here.',
      fromUser: false,
      source: 'MedicineMate verified app documentation',
    ),
  ];
  bool _isSending = false;

  final List<String> _suggestions = [
    'How do I add a medicine?',
    'How do I view history?',
    'How do I add a prescription?',
    'How do I change notification settings?',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    if (widget.provider == null) _provider.dispose();
    super.dispose();
  }

  Future<void> _addMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isSending) return;
    setState(() {
      _messages.add(_ChatMessage(text: trimmed, fromUser: true));
      _controller.clear();
      _isSending = true;
    });
    final response = await _provider.send(trimmed);
    if (!mounted) return;
    setState(() {
      _isSending = false;
      if (response != null) {
        _messages.add(
          _ChatMessage(
            text: response.text,
            fromUser: false,
            source: response.source,
          ),
        );
      } else if (_provider.error != null) {
        _messages.add(_ChatMessage(text: _provider.error!, fromUser: false));
      }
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
          const Card(
            margin: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: ListTile(
              leading: Icon(Icons.info_outline, color: Colors.teal),
              title: Text('App support answers are local and documented.'),
              subtitle: Text(
                'Clinical medication questions are unavailable until a secure backend is configured.',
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
          if (_isSending)
            const Padding(
              padding: EdgeInsets.all(8),
              child: CircularProgressIndicator(),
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
                        onPressed: _isSending
                            ? null
                            : () => _addMessage(suggestion),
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
                      onSubmitted: (value) => _addMessage(value),
                      decoration: const InputDecoration(
                        hintText: 'Ask a MedicineMate app-support question...',
                        prefixIcon: Icon(Icons.info_outline),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: IconButton(
                      onPressed: _isSending
                          ? null
                          : () => _addMessage(_controller.text),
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
