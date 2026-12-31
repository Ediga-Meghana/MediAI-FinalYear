import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'api.dart';
import 'voice_dialogs.dart';

const _muted = Color(0xFF526B73);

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
  final String? initialDraft;
  final VoidCallback? onInitialDraftApplied;

  const AssistantPage({
    super.key,
    required this.api,
    this.initialDraft,
    this.onInitialDraftApplied,
  });

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialDraft ?? '';
    if (widget.initialDraft?.isNotEmpty == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onInitialDraftApplied?.call();
      });
    }
  }

  final ScrollController _scrollController = ScrollController();

  final List<ChatMessage> _messages = [
    const ChatMessage(
      text: 'Hello! I am your MediAI assistant. '
          'How can I help you today?',
      isUser: false,
    ),
  ];

  bool _busy = false;
  final _history = <String>[];
  String? _requestId;

  String _newId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void _cancel() {
    final id = _requestId;
    if (id == null) return;
    _requestId = null;
    unawaited(widget.api.cancelChat(id));
    setState(() {
      _busy = false;
      _error = 'Request cancelled.';
    });
  }

  String? _error;
  String? _lastQuestion;

  static const _suggestions = [
    'How many tablets do I have left?',
    'Did I miss any medicines?',
    'Show my lifestyle records',
    'Show my health readings',
    'When is my next appointment?',
    'Which symptoms have I recorded?',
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
        content:
            Text('The combined draft is too long. Use a shorter voice input.'),
      ));
      return;
    }
    _controller.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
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

    final uiStarted = Stopwatch()..start();
    var requestMs = -1;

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

    final id = _newId();
    _requestId = id;
    _scrollToBottom();

    try {
      final result = await widget.api.request(
        'POST',
        '/assistant/chat',
        {
          'message': message,
          'requestId': id,
          'history': List<String>.of(_history),
        },
      );
      requestMs = uiStarted.elapsedMilliseconds;

      if (!mounted || _requestId != id) return;

      if (result is! Map ||
          result['reply'] is! String ||
          (result['reply'] as String).trim().isEmpty) {
        throw const ApiException(
          'The assistant returned an empty response.',
        );
      }

      final topic = result['topic'];
      final text = result['reply'] as String;
      // Never echo saved record values back to the model on the next turn.
      final summary = const {'GENERAL', 'FOOD', 'WELLNESS'}.contains(topic)
          ? text.substring(0, min(text.length, 700))
          : '';
      _history.addAll(['User: $message', 'Assistant [$topic]: $summary']);
      if (_history.length > 4) _history.removeRange(0, 2);
      setState(() {
        _messages.add(
          ChatMessage(
            text: result['reply'] as String,
            isUser: false,
          ),
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (kDebugMode) {
          debugPrint(
              'assistant timing stage=frontend outcome=success request_ms=$requestMs render_ms=${uiStarted.elapsedMilliseconds}');
        }
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
            'assistant timing stage=frontend outcome=failed elapsed_ms=${uiStarted.elapsedMilliseconds}');
      }
      if (mounted && _requestId == id) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Unable to contact MediAI. Please try again.';
        });
      }
    } finally {
      if (mounted && _requestId == id) {
        _requestId = null;
        setState(() => _busy = false);
        _scrollToBottom();
      }
    }
  }

  // Clear the current chat.

  void _newChat() {
    if (_busy) return;
    _history.clear();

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
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      color: colors.primaryContainer,
      child: Row(
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: colors.surface,
            child: Icon(
              Icons.smart_toy_outlined,
              color: colors.onPrimaryContainer,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MediAI Assistant',
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Your personal health companion',
                  style: TextStyle(
                    color: colors.onPrimaryContainer.withValues(alpha: 0.78),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'New chat',
            onPressed: _busy ? null : _newChat,
            icon: Icon(
              Icons.add_comment_outlined,
              color: colors.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  // Individual chat bubble.

  Widget _bubble(ChatMessage message) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment:
            message.isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!message.isUser) ...[
            CircleAvatar(
              radius: 15,
              backgroundColor: colors.primaryContainer,
              child: Icon(
                Icons.smart_toy_outlined,
                color: colors.onPrimaryContainer,
                size: 18,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.76,
              ),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: message.isUser ? colors.primary : colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: message.isUser
                    ? null
                    : Border.all(
                        color: colors.outlineVariant,
                      ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    message.text,
                    style: TextStyle(
                      color:
                          message.isUser ? colors.onPrimary : colors.onSurface,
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          SizedBox(width: 10),
          const Expanded(
              child: Text('Thinking with local AI...',
                  style: TextStyle(color: _muted, fontSize: 13))),
          TextButton(onPressed: _cancel, child: const Text('Cancel')),
        ],
      ),
    );
  }

  // Suggested questions.

  Widget _quickQuestions() {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 5,
        children: [
          for (final question in _suggestions.take(4))
            ActionChip(
              label: Text(
                question,
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: _busy ? null : () => _send(question),
              backgroundColor: colors.surface,
              labelStyle: TextStyle(color: colors.primary),
              side: BorderSide(color: colors.outlineVariant),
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
    final colors = Theme.of(context).colorScheme;
    return Container(
      color: colors.surface,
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
                      fillColor: Theme.of(context).scaffoldBackgroundColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(26),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Speak a question',
                  onPressed: _busy ? null : _voiceInput,
                  icon: Icon(Icons.mic_none,
                      color: Theme.of(context).colorScheme.primary),
                ),
                const SizedBox(width: 4),
                Material(
                  color: _busy
                      ? Colors.grey
                      : Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(24),
                  child: IconButton(
                    tooltip: 'Send message',
                    onPressed: _busy ? null : () => _send(_controller.text),
                    icon: Icon(
                      Icons.send_rounded,
                      color: Theme.of(context).colorScheme.onPrimary,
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
    final id = _requestId;
    _requestId = null;
    if (id != null) unawaited(widget.api.cancelChat(id));
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          _header(),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length + (_busy ? 1 : 0),
              itemBuilder: (context, index) {
                if (_busy && index == 0) {
                  return _loading();
                }

                final messageIndex =
                    _messages.length - 1 - (index - (_busy ? 1 : 0));

                return _bubble(
                  _messages[messageIndex],
                );
              },
            ),
          ),
          if (_messages.length == 1 &&
              !_busy &&
              MediaQuery.viewInsetsOf(context).bottom == 0)
            _quickQuestions(),
          if (_error != null) _errorPanel(),
          _inputArea(),
        ],
      ),
    );
  }
}
