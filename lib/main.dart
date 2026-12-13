import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';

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

class _QalbState extends State<Qalb> with WidgetsBindingObserver {
  _Access access = _Access.locked;
  bool get busy =>
      access == _Access.checking || access == _Access.waitingForFocus;
  int generation = 0;
  String? contact;
  final chats = {
    'Mira': ['Are we still on for Saturday?', 'Yes, see you at the library!'],
    'Dev': ['I finished the puzzle!'],
    'Aadi': ['The photos turned out great.'],
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (access == _Access.waitingForFocus) {
        setState(() => access = _Access.unlocked);
      }
      return;
    }
    // The device prompt can take focus without backgrounding the app.
    if (state == AppLifecycleState.inactive && busy) return;
    lock();
  }

  void lock() {
    generation++;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      access = _Access.locked;
      contact = null;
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
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Qalb Chats',
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff00675d),
      scaffoldBackgroundColor: const Color(0xfff6faf8),
    ),
    home: access != _Access.unlocked
        ? Scaffold(
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircleAvatar(
                        radius: 42,
                        child: Icon(Icons.lock_outline_rounded, size: 40),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Qalb Chats',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        access == _Access.failed
                            ? 'Couldn’t unlock. Check your device lock and try again.'
                            : 'Chats are locked.',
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
        : inbox(),
  );

  Widget inbox() {
    final name = contact;
    void back() => setState(() => contact = null);
    return PopScope(
      canPop: name == null,
      onPopInvokedWithResult: (popped, result) {
        if (!popped) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: name == null ? null : BackButton(onPressed: back),
          title: Text(name ?? 'Qalb Chats'),
          actions: [
            IconButton(
              tooltip: 'Lock chats',
              onPressed: lock,
              icon: const Icon(Icons.lock_outline),
            ),
          ],
        ),
        body: SafeArea(
          child: name == null
              ? ListView(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'Local demo · Messages stay on this device',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    for (final entry in chats.entries)
                      ListTile(
                        leading: CircleAvatar(child: Text(entry.key[0])),
                        title: Text(entry.key),
                        subtitle: Text(
                          entry.value.last,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => setState(() => contact = entry.key),
                      ),
                  ],
                )
              : Thread(messages: chats[name]!),
        ),
      ),
    );
  }
}

class Thread extends StatefulWidget {
  const Thread({super.key, required this.messages});
  final List<String> messages;
  @override
  State<Thread> createState() => _ThreadState();
}

class _ThreadState extends State<Thread> {
  final draft = TextEditingController();
  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  void send() {
    final value = draft.text.trim();
    if (value.isEmpty) return;
    setState(() => widget.messages.add(value));
    draft.clear();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView.builder(
          reverse: true,
          padding: const EdgeInsets.all(16),
          itemCount: widget.messages.length,
          itemBuilder: (context, i) {
            final index = widget.messages.length - 1 - i;
            final mine = index > 0;
            return Align(
              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .78,
                ),
                decoration: BoxDecoration(
                  color: mine ? const Color(0xffcef2e4) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                padding: const EdgeInsets.all(14),
                child: Text(widget.messages[index]),
              ),
            );
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: draft,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  hintText: 'Message',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => send(),
              ),
            ),
            IconButton.filled(
              tooltip: 'Send locally',
              onPressed: send,
              icon: const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    ],
  );
}
