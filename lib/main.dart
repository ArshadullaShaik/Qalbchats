import 'dart:async';

import 'wifi_store.dart';

import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';

import 'melody.dart';
import 'account.dart';
import 'local_store.dart';
import 'sudoku.dart';
import 'contacts.dart';

const violet = Color(0xff655edc);
const paper = Color(0xfff6f6f8);
const ink = Color(0xff22212b);
const muted = Color(0xff686778);

class Message {
  const Message.sent(this.text) : time = null, audio = false;
  const Message.received(this.text, this.time) : audio = false;
  const Message.melody() : text = 'Audio · 0:08', time = null, audio = true;
  final String text;
  final String? time;
  final bool audio;
}

void main() => runApp(
  Qalb(
    authenticate: () => LocalAuthentication().authenticate(
      localizedReason: 'Unlock Qalb Chats',
    ),
  ),
);

class Qalb extends StatefulWidget {
  const Qalb({super.key, required this.authenticate});
  final Future<bool> Function() authenticate;
  @override
  State<Qalb> createState() => _QalbState();
}

enum _Access { locked, checking, waitingForFocus, unlocked, failed }

class _QalbState extends State<Qalb> {
  final store = LocalStore();
  WifiStore? wifi;

  @override
  void dispose() {
    wifi?.close();
    super.dispose();
  }

  Future<void> toggleWifi(bool enable) async {
    final name = user!;
    setState(() => updating = true);
    final next = enable ? WifiStore(name) : null;
    try {
      if (!enable) await wifi!.discover(name, false);
      final allowed = next == null
          ? await store.visible(name)
          : await next.connect();
      if (!mounted || user != name) {
        next?.close();
        return;
      }
      wifi?.close();
      setState(() {
        wifi = next;
        visible = allowed;
      });
    } catch (e) {
      next?.close();
      messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            e is LocalError
                ? e.message
                : 'Cannot reach the Mac. Check Wi-Fi and the test server.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  String? user;
  int tab = 0;
  String shortcut = '';
  bool promptOnOpen = false;
  bool visible = false;

  Future<void> configureShortcut() async {
    final name = user!;
    final value = await showDialog<String>(
      context: navigator.currentState!.overlay!.context,
      barrierDismissible: false,
      builder: (_) => _ShortcutDialog(enabled: shortcut.isNotEmpty),
    );
    if (!mounted || user != name || value == null) return;
    setState(() => updating = true);
    try {
      await LocalStore.storage.write(key: 'shortcut.$name', value: value);
      if (mounted && user == name) setState(() => shortcut = value);
    } catch (_) {
      messenger.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Couldn’t save the shortcut. Try again in Account.'),
        ),
      );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  void navigate(int next, {bool fromPuzzle = false}) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      promptOnOpen = fromPuzzle;
      tab = next;
    });
  }

  bool updating = false;

  Future<void> enter(String name) async {
    String? saved;
    bool enabled;
    try {
      enabled = await store.visible(name);
    } catch (_) {
      messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('Couldn’t open this account. Try again.')),
      );
      return;
    }
    try {
      saved = await LocalStore.storage.read(key: 'shortcut.$name');
    } catch (_) {
      // Optional preferences must not prevent sign-in.
      saved = '';
    }
    if (mounted) {
      setState(() {
        shortcut = saved ?? '';
        user = name;
        visible = enabled;
        tab = 0;
      });
      if (saved == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && user == name) configureShortcut();
        });
      }
    }
  }

  Future<void> discover(bool enabled) async {
    setState(() => updating = true);
    try {
      await (wifi ?? store).discover(user!, enabled);
      if (mounted) setState(() => visible = enabled);
    } catch (_) {
      messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('Couldn’t update discovery.')),
      );
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  final navigator = GlobalKey<NavigatorState>();
  final messenger = GlobalKey<ScaffoldMessengerState>();

  Widget home() {
    final name = user;
    if (name == null) return AccountForm(store: store, enter: enter);
    final navigation = NavigationBar(
      selectedIndex: tab,
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xffe9e7ff),
      height: 70,
      onDestinationSelected: navigate,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.grid_on_rounded),
          label: 'Sudoku',
        ),
        NavigationDestination(
          icon: Icon(Icons.chat_bubble_outline_rounded),
          label: 'Chats',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline_rounded),
          label: 'Account',
        ),
      ],
    );
    if (tab == 1) {
      return ChatGate(
        authenticate: widget.authenticate,
        promptOnOpen: promptOnOpen,
        openAccount: () => navigate(2),
        user: name,
        store: wifi ?? store,
        navigation: navigation,
      );
    }
    return Scaffold(
      bottomNavigationBar: navigation,
      body: tab == 0
          ? Sudoku(
              user: name,
              shortcut: shortcut,
              openChats: () => navigate(1, fromPuzzle: true),
            )
          : SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      children: [
                        _Avatar(name, size: 74),
                        const SizedBox(height: 16),
                        Text(
                          '@$name',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          wifi == null
                              ? 'Local account · This device only'
                              : 'Wi-Fi test · Use fictional messages',
                          style: const TextStyle(color: muted),
                        ),
                        const SizedBox(height: 28),
                        if (relayHost.isNotEmpty)
                          Card(
                            child: SwitchListTile(
                              title: const Text('Wi-Fi test'),
                              subtitle: const Text(
                                'Turn this on to find other phones. Then enable Allow invitations so they can find you.',
                              ),
                              value: wifi != null,
                              onChanged: updating ? null : toggleWifi,
                            ),
                          ),
                        Card(
                          color: Colors.white,
                          elevation: 0,
                          child: SwitchListTile(
                            value: visible,
                            onChanged: updating ? null : discover,
                            title: Text(
                              wifi == null && relayHost.isNotEmpty
                                  ? 'Allow local invitations'
                                  : 'Allow invitations',
                            ),
                            subtitle: Text(
                              wifi != null
                                  ? 'Allow exact username search on the test server.'
                                  : 'Other accounts on this phone can invite you by exact username.',
                            ),
                          ),
                        ),
                        Card(
                          color: Colors.white,
                          elevation: 0,
                          child: ListTile(
                            title: const Text('Sudoku chat shortcut'),
                            subtitle: Text(
                              shortcut.isEmpty
                                  ? 'Off'
                                  : 'On · Device unlock required',
                            ),
                            onTap: updating ? null : configureShortcut,
                          ),
                        ),
                        const SizedBox(height: 24),
                        OutlinedButton.icon(
                          onPressed: updating
                              ? null
                              : () => setState(() {
                                  wifi?.close();
                                  wifi = null;
                                  shortcut = '';
                                  user = null;
                                  tab = 0;
                                }),
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('Sign out'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: navigator,
    scaffoldMessengerKey: messenger,
    debugShowCheckedModeBanner: false,
    title: 'Qalb Chats',
    theme: ThemeData(
      fontFamily: 'Poppins',
      colorScheme: ColorScheme.fromSeed(seedColor: violet)
          .copyWith(primary: violet, surface: paper, onSurface: ink),
      scaffoldBackgroundColor: paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: 'Poppins',
          fontWeight: FontWeight.w500,
          color: ink,
          fontSize: 23,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(210, 56),
          textStyle: const TextStyle(
            fontFamily: 'Poppins',
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ),
    home: home(),
  );
}

class ChatGate extends StatefulWidget {
  const ChatGate({
    super.key,
    required this.authenticate,
    this.store,
    this.user,
    this.navigation,
    this.promptOnOpen = false,
    this.openAccount,
  });
  final Future<bool> Function() authenticate;
  final LocalStore? store;
  final String? user;
  final Widget? navigation;
  final bool promptOnOpen;
  final VoidCallback? openAccount;
  @override
  State<ChatGate> createState() => _ChatGateState();
}

class _ChatGateState extends State<ChatGate> with WidgetsBindingObserver {
  _Access access = _Access.locked;
  bool get busy =>
      access == _Access.checking || access == _Access.waitingForFocus;
  int generation = 0;
  String? contact;
  bool people = false;
  String? loadError;
  int refreshId = 0;
  StreamSubscription<void>? subscription;

  Future<void> refresh([String? open]) async {
    final store = widget.store;
    if (store == null) return;
    final id = ++refreshId;
    final user = widget.user!;
    try {
      final links = await store.contacts(user);
      final local = <String, List<Message>>{};
      for (final entry in links.entries) {
        if (entry.value != 'accepted') continue;
        final messages = await store.history(user, entry.key);
        if (!mounted || id != refreshId) return;
        local['@${entry.key}'] = [
          for (final m in messages)
            if (m['from'] == user)
              Message.sent(m['text'])
            else
              Message.received(
                m['text'],
                TimeOfDay.fromDateTime(DateTime.parse(m['time']).toLocal())
                    .format(context),
              ),
        ];
      }
      if (!mounted || id != refreshId || access != _Access.unlocked) return;
      setState(() {
        chats.removeWhere((k, _) => k.startsWith('@'));
        chats.addAll(local);
        if (open != null && chats.containsKey('@$open')) contact = '@$open';
        if (contact?.startsWith('@') == true && !chats.containsKey(contact)) {
          contact = null;
        }
        if (open != null) people = false;
        loadError = null;
      });
    } catch (_) {
      if (mounted && id == refreshId) {
        setState(() => loadError = 'Couldn’t load contacts.');
      }
    }
  }

  final chats = {
    'Mira': [
      const Message.sent('Can you help me pick a song for the road trip?'),
      const Message.received(
        'Of course! What kind of mood are we going for? I’m thinking something mellow.',
        '11:28 am',
      ),
      const Message.melody(),
      const Message.received(
        'I love the piano in this one. Should I add it to our playlist?',
        '11:29 am',
      ),
      const Message.sent('Yes, please!'),
    ],
    'Dev': [const Message.received('I finished the puzzle!', '10:42 am')],
    'Aadi': [const Message.received('The photos turned out great.', '9:16 am')],
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final store = widget.store;
    if (store is WifiStore) {
      subscription = store.updates.listen((_) {
        if (mounted && !people && access == _Access.unlocked) refresh();
      });
    }
    if (widget.promptOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == 0) unlock();
      });
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (access == _Access.waitingForFocus) {
        setState(() => access = _Access.unlocked);
        refresh();
      }
      return;
    }
    // The device prompt can take focus without backgrounding the app.
    if (state == AppLifecycleState.inactive && busy) return;
    lock();
  }

  void lock() {
    generation++;
    refreshId++;
    people = false;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      access = _Access.locked;
      contact = null;
      chats.removeWhere((k, _) => k.startsWith('@'));
    });
  }

  Future<void> unlock() async {
    if (busy ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final attempt = generation;
    setState(() => access = _Access.checking);
    var ok = false;
    try {
      ok = await widget.authenticate();
    } catch (_) {
      // Device authentication may be unavailable or interrupted.
    }
    if (!mounted || attempt != generation) return;
    setState(() {
      access = !ok
          ? _Access.failed
          : switch (WidgetsBinding.instance.lifecycleState) {
              AppLifecycleState.resumed => _Access.unlocked,
              AppLifecycleState.inactive => _Access.waitingForFocus,
              _ => _Access.locked,
            };
    });
    if (access == _Access.unlocked) refresh();
  }

  @override
  Widget build(BuildContext context) => access != _Access.unlocked
      ? Scaffold(
          bottomNavigationBar: widget.navigation,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _Orb(
                      size: 88,
                      child: Icon(
                        Icons.lock_outline_rounded,
                        color: Colors.white,
                        size: 38,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Qalb Chats',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      access == _Access.failed
                          ? 'Couldn’t unlock. Check your device lock and try again.'
                          : 'Chats are locked.',
                      style: const TextStyle(color: muted, fontSize: 15),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 28),
                    FilledButton.icon(
                      onPressed: busy ? null : unlock,
                      icon: const Icon(Icons.lock_open),
                      label: Text(busy ? 'Checking…' : 'Unlock chats'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        )
      : inbox();

  Widget inbox() {
    final name = contact;
    void back() {
      setState(() {
        contact = null;
        people = false;
      });
      refresh();
    }

    return PopScope(
      canPop: name == null && !people,
      onPopInvokedWithResult: (popped, result) {
        if (!popped) back();
      },
      child: Scaffold(
        bottomNavigationBar: name == null && !people ? widget.navigation : null,
        appBar: AppBar(
          toolbarHeight: MediaQuery.sizeOf(context).height < 480 ? 56 : 76,
          leadingWidth: 80,
          leading: name == null && !people
              ? widget.store == null
                    ? null
                    : Center(
                        child: IconButton(
                          style: _roundButton,
                          tooltip: 'Contacts',
                          onPressed: () => setState(() {
                            refreshId++;
                            people = true;
                          }),
                          icon: const Icon(Icons.person_add_alt_1_rounded),
                        ),
                      )
              : Center(
                  child: IconButton(
                    style: _roundButton,
                    tooltip: 'Back',
                    onPressed: back,
                    icon: const Icon(Icons.arrow_back_rounded, size: 23),
                  ),
                ),
          title: Text(
            people ? 'Contacts' : name ?? 'Qalb Chats',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              style: _roundButton,
              tooltip: 'Lock chats',
              onPressed: lock,
              icon: const Icon(
                Icons.lock_rounded,
                color: Color(0xffe6a21d),
                size: 22,
              ),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: people
                  ? Contacts(
                      user: widget.user!,
                      store: widget.store!,
                      open: (peer) => refresh(peer),
                      openAccount: widget.openAccount,
                    )
                  : name == null
                  ? ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6, bottom: 22),
                          child: Text(
                            widget.store is WifiStore
                                ? 'Wi-Fi test · Add a contact above'
                                : 'Local demo · Messages stay on this device',
                            style: const TextStyle(color: muted, fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        if (loadError != null)
                          TextButton(
                            onPressed: () => refresh(),
                            child: Text(loadError!),
                          ),
                        for (final entry in [
                          ...chats.entries.where((e) => e.key.startsWith('@')),
                          if (widget.store is! WifiStore)
                            ...chats.entries.where(
                              (e) => !e.key.startsWith('@'),
                            ),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                leading: _Avatar(entry.key, size: 48),
                                title: Text(
                                  entry.key,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  entry.value.isEmpty
                                      ? 'Start a conversation'
                                      : entry.value.last.text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: muted),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: muted,
                                ),
                                onTap: () =>
                                    setState(() => contact = entry.key),
                              ),
                            ),
                          ),
                      ],
                    )
                  : Thread(
                      name: name,
                      messages: chats[name]!,
                      onDelivered: widget.store is WifiStore
                          ? () => refresh()
                          : null,
                      deliver: name.startsWith('@')
                          ? (text) => widget.store!.send(
                              widget.user!,
                              name.substring(1),
                              text,
                            )
                          : null,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

final _roundButton = IconButton.styleFrom(
  backgroundColor: Colors.white,
  foregroundColor: ink,
  fixedSize: const Size.square(48),
);

class _Orb extends StatelessWidget {
  const _Orb({required this.size, required this.child, this.hue = 0});
  final double size;
  final Widget child;
  final double hue;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        transform: GradientRotation(hue),
        colors: const [
          Color(0xffb7c6ff),
          Color(0xff7160cd),
          Color(0xffc857a4),
          Color(0xffffbd73),
        ],
        stops: const [0, .38, .68, 1],
      ),
    ),
    child: child,
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.size = 38});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: _Orb(
      size: size,
      hue: name == 'Mira'
          ? 0
          : name == 'Dev'
          ? 2
          : 4,
      child: Text(
        name.startsWith('@') ? name[1].toUpperCase() : name[0].toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontSize: size * .44,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class Thread extends StatefulWidget {
  const Thread({
    super.key,
    required this.name,
    required this.messages,
    this.deliver,
    this.onDelivered,
  });
  final String name;
  final List<Message> messages;
  final Future<void> Function(String)? deliver;
  final VoidCallback? onDelivered;
  @override
  State<Thread> createState() => _ThreadState();
}

class _ThreadState extends State<Thread> {
  final draft = TextEditingController();
  final scroll = ScrollController();
  @override
  void dispose() {
    draft.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool sending = false;
  Future<void> send() async {
    final value = draft.text.trim();
    if (value.isEmpty || sending) return;
    if (widget.deliver != null) {
      setState(() => sending = true);
      try {
        await widget.deliver!(value);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Message not sent. Please retry.')),
          );
        }
        return;
      } finally {
        if (mounted) setState(() => sending = false);
      }
      if (!mounted) return;
    }
    setState(() => widget.messages.add(Message.sent(value)));
    widget.onDelivered?.call();
    if (draft.text.trim() == value) draft.clear();
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final compact = height < 480;
    final gap = compact ? 8.0 : ((height - 600) / 5).clamp(18.0, 54.0);
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: scroll,
            reverse: true,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            itemCount: widget.messages.length,
            itemBuilder: (context, i) {
              final message = widget.messages[widget.messages.length - 1 - i];
              return Padding(
                key: ObjectKey(message),
                padding: EdgeInsets.only(bottom: gap),
                child: _MessageView(widget.name, message),
              );
            },
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            22,
            compact ? 4 : 12,
            16,
            compact ? 4 : 12,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  style: const TextStyle(fontSize: 16, color: ink),
                  cursorColor: violet,
                  textInputAction: TextInputAction.send,
                  decoration: const InputDecoration(
                    hintText: 'Message',
                    hintStyle: TextStyle(color: muted),
                    border: InputBorder.none,
                  ),
                  onSubmitted: (_) => send(),
                ),
              ),
              IconButton.filled(
                style: IconButton.styleFrom(
                  fixedSize: Size.square(compact ? 48 : 54),
                  backgroundColor: violet,
                  foregroundColor: Colors.white,
                ),
                tooltip: widget.onDelivered == null
                    ? 'Send locally'
                    : 'Send message',
                onPressed: sending ? null : send,
                icon: const Icon(Icons.arrow_upward_rounded, size: 26),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView(this.name, this.message);
  final String name;
  final Message message;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      message.text,
      style: const TextStyle(
        fontSize: 17,
        height: 1.45,
        letterSpacing: -.2,
        color: ink,
      ),
    );
    if (message.time != null) {
      return Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Avatar(name),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.time!,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            text,
          ],
        ),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: message.audio
              ? 310
              : (MediaQuery.sizeOf(context).width * .69).clamp(140, 440),
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(22),
            topRight: Radius.circular(22),
            bottomLeft: Radius.circular(22),
            bottomRight: Radius.circular(5),
          ),
        ),
        padding: message.audio
            ? const EdgeInsets.fromLTRB(10, 11, 18, 11)
            : const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
        child: message.audio ? const Melody() : text,
      ),
    );
  }
}

class _ShortcutDialog extends StatefulWidget {
  const _ShortcutDialog({required this.enabled});
  final bool enabled;
  @override
  State<_ShortcutDialog> createState() => _ShortcutDialogState();
}

class _ShortcutDialogState extends State<_ShortcutDialog> {
  String digits = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Sudoku chat shortcut'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Choose four digits from 1 to 9. Tap them on the Sudoku keypad with no square selected to open Chats. Device authentication is still required.',
        ),
        TextField(
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 4,
          enableSuggestions: false,
          autocorrect: false,
          enableIMEPersonalizedLearning: false,
          onChanged: (value) => setState(() => digits = value),
          decoration: InputDecoration(
            labelText: 'Four digits',
            errorText: RegExp('[^1-9]').hasMatch(digits)
                ? 'Use only digits 1–9.'
                : null,
          ),
        ),
      ],
    ),
    actions: [
      if (widget.enabled)
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context, ''),
        child: Text(widget.enabled ? 'Turn off' : 'Skip'),
      ),
      TextButton(
        onPressed: RegExp(r'^[1-9]{4}$').hasMatch(digits)
            ? () => Navigator.pop(context, digits)
            : null,
        child: const Text('Save'),
      ),
    ],
  );
}
