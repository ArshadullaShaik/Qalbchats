import 'package:material_ui/material_ui.dart';

import 'local_store.dart';

class Contacts extends StatefulWidget {
  const Contacts({
    super.key,
    required this.user,
    required this.store,
    required this.open,
  });
  final String user;
  final LocalStore store;
  final ValueChanged<String> open;
  @override
  State<Contacts> createState() => _ContactsState();
}

class _ContactsState extends State<Contacts> {
  final name = TextEditingController();
  Map<String, String> peers = {};
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> refresh([String? action, String? peer]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (action != null) await widget.store.change(widget.user, peer!, action);
      final result = await widget.store.contacts(widget.user);
      if (!mounted) return;
      if (action == 'invite') name.clear();
      setState(() => peers = result);
    } on LocalError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t load local contacts.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
    children: [
      const Text(
        'Invite by exact username',
        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
      ),
      const SizedBox(height: 6),
      const Text(
        'Only local accounts with discovery turned on can receive invitations.',
      ),
      const SizedBox(height: 14),
      TextField(
        controller: name,
        enabled: !busy,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        decoration: InputDecoration(
          prefixText: '@',
          labelText: 'Username',
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.circular(18),
          ),
          suffixIcon: IconButton(
            tooltip: 'Send invitation',
            onPressed: busy
                ? null
                : () => refresh('invite', username(name.text)),
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ),
      ),
      if (error != null)
        Semantics(
          liveRegion: true,
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (busy) const LinearProgressIndicator(),
      const SizedBox(height: 20),
      for (final MapEntry(key: peer, value: state) in peers.entries)
        if (state != 'blocked')
          Card(
            color: Colors.white,
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '@$peer',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (state == 'sent') const Text('Invitation sent'),
                  if (state == 'received') const Text('Wants to chat'),
                  Wrap(
                    children: [
                      if (state == 'received') ...[
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => refresh('accept', peer),
                          child: const Text('Accept'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => refresh('decline', peer),
                          child: const Text('Decline'),
                        ),
                      ],
                      if (state == 'accepted')
                        TextButton(
                          onPressed: busy ? null : () => widget.open(peer),
                          child: const Text('Message'),
                        ),
                      TextButton(
                        onPressed: busy ? null : () => refresh('block', peer),
                        child: const Text('Block'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
    ],
  );
}
