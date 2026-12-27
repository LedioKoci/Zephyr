import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../spike/spike_controller.dart';
import '../spike/spike_screen.dart';
import 'chat_controller.dart';
import 'chat_models.dart';
import 'quick_panel.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.chatController,
    required this.spikeController,
  });

  final ChatController chatController;
  final SpikeController spikeController;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _composerController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.chatController.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.chatController.removeListener(_onStateChanged);
    _composerController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients && widget.chatController.isGenerating) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = _composerController.text.trim();
    if (text.isEmpty || widget.chatController.isGenerating) return;
    _composerController.clear();
    await widget.chatController.sendMessage(text);
  }

  void _openModelAndDiagnostics() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpikeScreen(controller: widget.spikeController),
      ),
    );
  }

  void _openQuickPanel() {
    QuickPanelSheet.show(
      context,
      controller: widget.chatController,
      onExpandToFullChat: () {
        // Already on full chat screen.
      },
    );
  }

  Future<void> _renameConversation(Conversation conversation) async {
    final editController = TextEditingController(text: conversation.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename chat'),
        content: TextField(
          controller: editController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Conversation title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(editController.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    editController.dispose();
    if (result != null && result.trim().isNotEmpty) {
      await widget.chatController.renameConversation(conversation, result);
    }
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Settings',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.memory_rounded),
                title: const Text('Model & Diagnostics'),
                subtitle: const Text('Manage, remove, or test models on device'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _openModelAndDiagnostics();
                },
              ),
              ListTile(
                leading: const Icon(Icons.bolt_rounded),
                title: const Text('Quick Panel preview'),
                subtitle: const Text('Compact bottom sheet for fast lookups'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _openQuickPanel();
                },
              ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Back Tap shortcut guide',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Settings → Accessibility → Touch → Back Tap → Double Tap → "Ask assistant".\n'
                      'You can also assign "Ask assistant" to the Action button.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                leading: Icon(Icons.delete_forever_rounded, color: Theme.of(context).colorScheme.error),
                title: Text(
                  'Delete all data',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                subtitle: const Text('Deletes all saved conversations from this iPhone'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      title: const Text('Delete all chats?'),
                      content: const Text(
                        'This permanently removes all saved conversations on this device. Your downloaded model will not be deleted.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(dCtx).pop(false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.error,
                          ),
                          onPressed: () => Navigator.of(dCtx).pop(true),
                          child: const Text('Delete'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    await widget.chatController.deleteAllData();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.chatController;
    final messages = controller.messages;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.air_rounded, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text(controller.isTemporaryChat ? 'Temporary Chat' : 'Zephyr'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: controller.isTemporaryChat ? 'Exit temporary chat' : 'Temporary chat',
            icon: Icon(
              controller.isTemporaryChat ? Icons.visibility_off_rounded : Icons.visibility_off_outlined,
              color: controller.isTemporaryChat ? theme.colorScheme.tertiary : null,
            ),
            onPressed: () => controller.toggleTemporaryChat(!controller.isTemporaryChat),
          ),
          IconButton(
            tooltip: 'New chat',
            icon: const Icon(Icons.edit_square),
            onPressed: () => controller.startNewChat(temporary: false),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    Icon(Icons.air_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Zephyr',
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'New chat',
                      icon: const Icon(Icons.add_rounded),
                      onPressed: () {
                        controller.startNewChat(temporary: false);
                        Navigator.of(context).pop();
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: TextField(
                  controller: _searchController,
                  onChanged: (q) => controller.refreshConversations(query: q),
                  decoration: InputDecoration(
                    hintText: 'Search chats…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SwitchListTile(
                dense: true,
                secondary: const Icon(Icons.visibility_off_outlined, size: 20),
                title: const Text('Temporary chat'),
                subtitle: const Text('Not saved to history'),
                value: controller.isTemporaryChat,
                onChanged: (value) {
                  controller.toggleTemporaryChat(value);
                  Navigator.of(context).pop();
                },
              ),
              const Divider(height: 1),
              Expanded(
                child: controller.conversations.isEmpty
                    ? Center(
                        child: Text(
                          'No saved chats yet',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: controller.conversations.length,
                        itemBuilder: (context, index) {
                          final conv = controller.conversations[index];
                          final isSelected =
                              !controller.isTemporaryChat && controller.activeConversation?.id == conv.id;
                          return ListTile(
                            selected: isSelected,
                            title: Text(
                              conv.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () {
                              controller.selectConversation(conv);
                              Navigator.of(context).pop();
                            },
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'rename') {
                                  _renameConversation(conv);
                                } else if (action == 'delete') {
                                  controller.deleteConversation(conv);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'rename', child: Text('Rename')),
                                PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Settings'),
                subtitle: const Text('Model & Diagnostics, Back Tap'),
                onTap: () {
                  Navigator.of(context).pop();
                  _openSettingsSheet();
                },
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          if (controller.isTemporaryChat)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: theme.colorScheme.tertiaryContainer,
              child: Row(
                children: [
                  Icon(Icons.visibility_off_rounded, size: 16, color: theme.colorScheme.onTertiaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Temporary chat — never saved to history or search.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (controller.statusMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  if (controller.isLoadingModel)
                    const Padding(
                      padding: EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      controller.statusMessage!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.air_rounded, size: 48, color: theme.colorScheme.primary),
                          const SizedBox(height: 12),
                          Text(
                            'Ask Zephyr anything',
                            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Offline AI assistant running privately on your iPhone.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
                      final isUser = msg.role == MessageRole.user;
                      final isLast = index == messages.length - 1;
                      return Align(
                        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.82,
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 5),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isUser
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isUser)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    'Zephyr AI',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              SelectableText(
                                msg.content.isEmpty && msg.isStreaming ? '…' : msg.content,
                                style: theme.textTheme.bodyLarge,
                              ),
                              if (!isUser && !msg.isStreaming && msg.content.isNotEmpty)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Copy',
                                      icon: const Icon(Icons.copy_rounded, size: 16),
                                      onPressed: () {
                                        Clipboard.setData(ClipboardData(text: msg.content));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('Copied to clipboard')),
                                        );
                                      },
                                    ),
                                    if (isLast)
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: 'Regenerate',
                                        icon: const Icon(Icons.refresh_rounded, size: 16),
                                        onPressed: controller.regenerateLastReply,
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _composerController,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: 'Message Zephyr…',
                            filled: true,
                            fillColor: theme.colorScheme.surfaceContainerHighest,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (controller.isGenerating)
                        IconButton.filledTonal(
                          onPressed: controller.stopGeneration,
                          icon: const Icon(Icons.stop_rounded),
                          tooltip: 'Stop generating',
                        )
                      else
                        IconButton.filled(
                          onPressed: _send,
                          icon: const Icon(Icons.arrow_upward_rounded),
                          tooltip: 'Send message',
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'AI can be wrong. Check important information.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
