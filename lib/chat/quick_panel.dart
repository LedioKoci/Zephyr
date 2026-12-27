import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chat_controller.dart';
import 'chat_models.dart';

/// Compact bottom panel designed for quick "on the go" lookups (e.g. triggered
/// via iPhone Back Tap / Action button / Shortcuts).
///
/// Starts small like a search bar and grows with its content up to 50% of the
/// screen height, then scrolls inside. Dragging up or tapping the expand icon
/// transitions straight into the full chat screen.
class QuickPanelSheet extends StatefulWidget {
  const QuickPanelSheet({
    super.key,
    required this.controller,
    required this.onExpandToFullChat,
  });

  final ChatController controller;
  final VoidCallback onExpandToFullChat;

  static Future<void> show(
    BuildContext context, {
    required ChatController controller,
    required VoidCallback onExpandToFullChat,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => QuickPanelSheet(
        controller: controller,
        onExpandToFullChat: () {
          Navigator.of(sheetContext).pop();
          onExpandToFullChat();
        },
      ),
    );
  }

  @override
  State<QuickPanelSheet> createState() => _QuickPanelSheetState();
}

class _QuickPanelSheetState extends State<QuickPanelSheet> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _submit() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || widget.controller.isGenerating) return;
    _inputController.clear();
    await widget.controller.sendMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    final maxHeight = media.size.height * 0.50;
    final bottomInset = media.viewInsets.bottom;
    final messages = widget.controller.messages;
    final lastExchange = messages.length > 2 ? messages.sublist(messages.length - 2) : messages;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: GestureDetector(
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -300) {
            widget.onExpandToFullChat();
          }
        },
        child: Container(
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 18,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                // Drag handle
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 8, 4),
                  child: Row(
                    children: [
                      Icon(Icons.air_rounded, size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 6),
                      Text(
                        widget.controller.isTemporaryChat ? 'Zephyr (Temporary)' : 'Ask Zephyr',
                        style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Open full chat',
                        icon: const Icon(Icons.open_in_full_rounded, size: 18),
                        onPressed: widget.onExpandToFullChat,
                      ),
                    ],
                  ),
                ),
                if (widget.controller.statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Text(
                      widget.controller.statusMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                    ),
                  ),
                if (lastExchange.isNotEmpty)
                  Flexible(
                    child: ListView.builder(
                      controller: _scrollController,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      itemCount: lastExchange.length,
                      itemBuilder: (context, index) {
                        final msg = lastExchange[index];
                        final isUser = msg.role == MessageRole.user;
                        return Align(
                          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? theme.colorScheme.primaryContainer
                                  : theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SelectableText(
                                  msg.content.isEmpty && msg.isStreaming ? '…' : msg.content,
                                  style: theme.textTheme.bodyMedium,
                                ),
                                if (!isUser && !msg.isStreaming && msg.content.isNotEmpty)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: InkWell(
                                      onTap: () {
                                        Clipboard.setData(ClipboardData(text: msg.content));
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Icon(
                                          Icons.copy_rounded,
                                          size: 14,
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          autofocus: true,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            hintText: 'Ask anything offline…',
                            isDense: true,
                            filled: true,
                            fillColor: theme.colorScheme.surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (widget.controller.isGenerating)
                        IconButton.filledTonal(
                          onPressed: widget.controller.stopGeneration,
                          icon: const Icon(Icons.stop_rounded),
                          tooltip: 'Stop',
                        )
                      else
                        IconButton.filled(
                          onPressed: _submit,
                          icon: const Icon(Icons.arrow_upward_rounded),
                          tooltip: 'Send',
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
