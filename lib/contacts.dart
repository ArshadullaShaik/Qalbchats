import 'dart:async';

import 'wifi_store.dart';

import 'package:material_ui/material_ui.dart';

import 'local_store.dart';

class Contacts extends StatefulWidget {
  const Contacts({
    super.key,
    required this.user,
    required this.store,
    required this.open,
    this.openAccount,
  });
  final VoidCallback? openAccount;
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
  StreamSubscription<void>? subscription;
  String? match;
  Future<void> search() async {
    if (busy) return;
    final input = name.text;
    setState(() {
      busy = true;
      error = null;
      match = null;
    });
    try {
      await (widget.store as WifiStore).lookup(input);
      if (mounted) setState(() => match = username(input));
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is LocalError
              ? e.message
              : 'Search unavailable. Check Wi-Fi.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? error;

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    if (store is WifiStore) {
      subscription = store.updates.listen((_) => refresh());
    }
    refresh();
  }

  @override
  void dispose() {
    subscription?.cancel();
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
      if (action == 'invite') {
        name.clear();
        match = null;
      }
      setState(() => peers = result);
    } on LocalError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Couldn’t load contacts. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
    children: [
      Text(
        widget.store is WifiStore
            ? 'Search by exact username'
            : 'Invite by exact username',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
      ),
      const SizedBox(height: 6),
      Text(
        widget.store is WifiStore
            ? 'On the other phone, enable Wi-Fi test and Allow invitations in Account.'
            : 'Only local accounts with discovery turned on can receive invitations.',
      ),
      if (widget.store is! WifiStore &&
          relayHost.isNotEmpty &&
          widget.openAccount != null)
        OutlinedButton.icon(
          onPressed: widget.openAccount,
          icon: const Icon(Icons.wifi),
          label: const Text('Open Wi-Fi test in Account'),
        ),
      const SizedBox(height: 14),
      TextField(
        controller: name,
        onChanged: (_) => setState(() {
          match = null;
          error = null;
        }),
        onSubmitted: widget.store is WifiStore ? (_) => search() : null,
        enabled: !busy,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        decoration: InputDecoration(
          hintText: '@maya.42',
          labelText: 'Username',
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.circular(18),
          ),
          suffixIcon: widget.store is WifiStore
              ? IconButton(
                  tooltip: 'Search',
                  onPressed: busy ? null : search,
                  icon: const Icon(Icons.search),
                )
              : IconButton(
                  tooltip: 'Send invitation',
                  onPressed: busy ? null : () => refresh('invite', name.text),
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                ),
        ),
      ),
      if (match != null && !peers.containsKey(match))
        ListTile(
          title: Text('@$match'),
          trailing: TextButton(
            onPressed: busy ? null : () => refresh('invite', match),
            child: const Text('Invite'),
          ),
        ),
      if (widget.store is WifiStore)
        TextButton(
          onPressed: busy ? null : () => refresh(),
          child: const Text('Refresh contacts'),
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
