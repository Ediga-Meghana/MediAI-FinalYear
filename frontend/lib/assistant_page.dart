import 'package:flutter/material.dart';
import 'api.dart';
import 'voice_dialogs.dart';

const _teal = Color(0xFF087F84);
const _ink = Color(0xFF163A48);
const _muted = Color(0xFF526B73);
const _background = Color(0xFFF1F7F7);

class ChatMessage {
  final String text;
  final bool isUser;

  const ChatMessage({
    required this.text,
    required this.isUser,
  });
}

class AssistantPage extends StatefulWidget {
  final Api api;

  const AssistantPage({
    super.key,
    required this.api,
  });

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final TextEditingController _controller =
      TextEditingController();

  final ScrollController _scrollController =
      ScrollController();

  final List<ChatMessage> _messages = [
    const ChatMessage(
      text: 'Hello! I am your MediAI assistant. '
          'How can I help you today?',
      isUser: false,
    ),
  ];

  bool _busy = false;

  String? _error;
  String? _lastQuestion;

  static const _suggestions = [
    'How many tablets do I have left?',
    'Did I miss any medicines?',
    'Show my lifestyle records',
    'Show my health readings',
  ];

  // Scroll to the latest message.

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  // Voice input is a draft only. The user still presses Send.
  Future<void> _voiceInput() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final spoken = await showVoiceInput(context);
    if (!mounted || spoken == null || spoken.trim().isEmpty) return;
    final old = _controller.text.trim();
    final draft = old.isEmpty ? spoken.trim() : '$old ${spoken.trim()}';
    if (draft.length > 1000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('The combined draft is too long. Use a shorter voice input.'),
      ));
      return;
    }
    _controller.value = TextEditingValue(
      text: draft, selection: TextSelection.collapsed(offset: draft.length),
    );
  }

  // Send a question to our AI backend.

  Future<void> _send(
    String input, {
    bool retry = false,
  }) async {
    final message = input.trim();

    if (message.isEmpty || _busy) return;

    if (message.length > 1000) {
      setState(() {
        _error = 'Please enter a shorter message.';
      });
      return;
    }

    setState(() {
      if (!retry) {
        _messages.add(
          ChatMessage(
            text: message,
            isUser: true,
          ),
        );
        _controller.clear();
      }

      _busy = true;
      _error = null;
      _lastQuestion = message;
    });

    _scrollToBottom();

    try {
      final result = await widget.api.request(
        'POST',
        '/assistant/chat',
        {
          'message': message,
        },
      );

      if (!mounted) return;

      if (result is! Map ||
          result['reply'] is! String ||
          (result['reply'] as String).trim().isEmpty) {
        throw const ApiException(
          'The assistant returned an empty response.',
        );
      }

      setState(() {
        _messages.add(
          ChatMessage(
            text: result['reply'] as String,
            isUser: false,
          ),
        );
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Unable to contact MediAI. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToBottom();
      }
    }
  }

  // Clear the current chat.

  void _newChat() {
    if (_busy) return;

    setState(() {
      _messages
        ..clear()
        ..add(
          const ChatMessage(
            text: 'Hello! What would you like to know today?',
            isUser: false,
          ),
        );

      _controller.clear();
      _error = null;
      _lastQuestion = null;
    });
  }

  // Chat header.

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            _teal,
            Color(0xFF075A67),
          ],
        ),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 25,
            backgroundColor: Colors.white,
            child: Icon(
              Icons.smart_toy_outlined,
              color: _teal,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MediAI Assistant',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Your personal health companion',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New chat',
            onPressed: _busy ? null : _newChat,
            icon: const Icon(
              Icons.add_comment_outlined,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  // Individual chat bubble.

  Widget _bubble(ChatMessage message) {
    return Align(
      alignment: message.isUser
          ? Alignment.centerRight
          : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: message.isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!message.isUser) ...[
            const CircleAvatar(
              radius: 15,
              backgroundColor: Color(0xFFDDEFEF),
              child: Icon(
                Icons.smart_toy_outlined,
                color: _teal,
                size: 18,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth:
                    MediaQuery.sizeOf(context).width * 0.76,
              ),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: message.isUser
                    ? _teal
                    : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: message.isUser
                    ? null
                    : Border.all(
                        color: const Color(0xFFD9E7E9),
                      ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    message.text,
                    style: TextStyle(
                      color: message.isUser ? Colors.white : _ink,
                      fontSize: 15,
                      height: 1.5,
                    ),
                  ),
                  if (!message.isUser)
                    TextButton.icon(
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        showSpokenReply(context, message.text);
                      },
                      icon: const Icon(Icons.volume_up_outlined, size: 19),
                      label: const Text('Listen'),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Show loading animation while AI responds.

  Widget _loading() {
    return const Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _teal,
            ),
          ),
          SizedBox(width: 10),
          Text(
            'MediAI is thinking...',
            style: TextStyle(
              color: _muted,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  // Suggested questions.

  Widget _quickQuestions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 5,
        children: [
          for (final question in _suggestions)
            ActionChip(
              label: Text(
                question,
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: _busy
                  ? null
                  : () => _send(question),
              backgroundColor: Colors.white,
              labelStyle: const TextStyle(color: _teal),
              side: const BorderSide(
                color: Color(0xFFD9E7E9),
              ),
            ),
        ],
      ),
    );
  }

  // Display errors and allow a retry.

  Widget _errorPanel() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F0),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _error ?? '',
              style: const TextStyle(
                color: Color(0xFFB91C1C),
              ),
            ),
          ),
          if (_lastQuestion != null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _send(
                        _lastQuestion!,
                        retry: true,
                      ),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  // Message input.

  Widget _inputArea() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_busy,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 1000,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (value) => _send(value),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Ask MediAI...',
                      filled: true,
                      fillColor: _background,
                      contentPadding:
                          const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(26),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Speak a question',
                  onPressed: _busy ? null : _voiceInput,
                  icon: const Icon(Icons.mic_none, color: _teal),
                ),
                const SizedBox(width: 4),
                Material(
                  color: _busy ? Colors.grey : _teal,
                  borderRadius: BorderRadius.circular(24),
                  child: IconButton(
                    tooltip: 'Send message',
                    onPressed: _busy
                        ? null
                        : () => _send(_controller.text),
                    icon: const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            const Text(
              'For health record support, not medical diagnosis. '
              'Prototype: use test data only.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                color: _muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _background,
      child: Column(
        children: [
          _header(),

          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount:
                  _messages.length + (_busy ? 1 : 0),
              itemBuilder: (context, index) {
                if (_busy && index == 0) {
                  return _loading();
                }

                final messageIndex = _messages.length -
                    1 -
                    (index - (_busy ? 1 : 0));

                return _bubble(
                  _messages[messageIndex],
                );
              },
            ),
          ),

          if (_messages.length == 1 && !_busy && MediaQuery.viewInsetsOf(context).bottom == 0)
            _quickQuestions(),

          if (_error != null)
            _errorPanel(),

          _inputArea(),
        ],
      ),
    );
  }
}
