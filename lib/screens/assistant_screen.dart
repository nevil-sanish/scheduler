import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../services/assistant.dart';
import '../state.dart';

class _Msg {
  _Msg(this.text, this.mine);
  final String text;
  final bool mine;
}

/// Chat with the Gemini assistant by typing or talking. Replies are spoken; after a
/// spoken question it listens again so a conversation can continue hands-free.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  late final Assistant _ai = Assistant(context.read<AppState>(), confirm: _confirm);

  Future<bool> _confirm(String what) async {
    if (!mounted) return false;
    await _tts.stop();
    if (!mounted) return false;
    final lines = what.split('\n');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(lines.first),
        content: lines.length > 1 ? Text(lines.skip(1).join('\n')) : null,
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Yes, do it')),
        ],
      ),
    );
    return ok ?? false;
  }
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _msgs = <_Msg>[];
  bool _busy = false;
  bool _listening = false;
  bool _speak = true;
  bool _handsFree = false;
  bool? _hasKey;
  String _partial = '';

  @override
  void initState() {
    super.initState();
    Assistant.apiKey().then((k) => mounted ? setState(() => _hasKey = k != null) : null);
    _tts
      ..setLanguage('en-US')
      ..setSpeechRate(0.5)
      ..setCompletionHandler(() {
        if (_handsFree && mounted) _listen();
      });
  }

  @override
  void dispose() {
    _silence?.cancel();
    _handsFree = false;
    _speech.cancel();
    _tts.stop();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text, {bool voice = false}) async {
    text = text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    _handsFree = voice;
    setState(() {
      _msgs.add(_Msg(text, true));
      _busy = true;
      _partial = '';
    });
    _toEnd();
    String reply;
    try {
      reply = await _ai.send(text);
    } catch (e) {
      reply = 'Something went wrong: $e';
    }
    if (!mounted) return;
    if (reply.isEmpty) reply = 'Done.';
    setState(() {
      _msgs.add(_Msg(reply, false));
      _busy = false;
    });
    _toEnd();
    if (_speak) {
      await _tts.speak(reply);
    } else if (_handsFree) {
      _listen();
    }
  }

  // Android's recognizer ends a session after a short pause, so sessions are chained
  // and the words collected until the user is quiet for [_quiet].
  static const _quiet = Duration(seconds: 3);
  static const _nothingSaid = Duration(seconds: 8);
  String _heard = '';
  Timer? _silence;

  void _armSilence(Duration d) {
    _silence?.cancel();
    _silence = Timer(d, _finishListening);
  }

  Future<void> _finishListening() async {
    _silence?.cancel();
    if (!_listening) return;
    // _partial already holds the earlier sessions' words plus the current one.
    final text = (_partial.trim().isNotEmpty ? _partial : _heard).trim();
    setState(() => _listening = false);
    await _speech.stop();
    if (text.isEmpty) {
      _handsFree = false;
    } else {
      _send(text, voice: true);
    }
  }

  Future<void> _listen() async {
    if (_listening) {
      _handsFree = false;
      return _finishListening();
    }
    await _tts.stop();
    final ok = await _speech.initialize(
      onStatus: (s) {
        if (!mounted || !_listening) return;
        if (s == 'done' || s == 'notListening') {
          // The recognizer stopped on a short pause: keep listening.
          Future<void>.delayed(const Duration(milliseconds: 150), () {
            if (mounted && _listening && !_speech.isListening) _session();
          });
        }
      },
      onError: (e) {
        if (!mounted || !_listening) return;
        if (e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout') {
          Future<void>.delayed(const Duration(milliseconds: 150), () {
            if (mounted && _listening && !_speech.isListening) _session();
          });
        } else {
          _finishListening();
        }
      },
    );
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Speech recognition is not available. Allow the microphone.')));
      }
      return;
    }
    setState(() {
      _listening = true;
      _partial = '';
      _heard = '';
    });
    _armSilence(_nothingSaid);
    await _session();
  }

  Future<void> _session() async {
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'en_US',
        pauseFor: const Duration(seconds: 5),
        listenFor: const Duration(seconds: 60),
        partialResults: true,
        cancelOnError: false,
      ),
      onResult: (r) {
        if (!mounted || !_listening) return;
        final words = r.recognizedWords.trim();
        if (words.isNotEmpty) _armSilence(_quiet);
        if (r.finalResult) {
          if (words.isNotEmpty) _heard = '$_heard $words'.trim();
          setState(() => _partial = _heard);
        } else {
          setState(() => _partial = '$_heard $words'.trim());
        }
      },
    );
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistant'),
        actions: [
          IconButton(
            tooltip: _speak ? 'Mute spoken replies' : 'Speak replies',
            icon: Icon(_speak ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              setState(() => _speak = !_speak);
              if (!_speak) _tts.stop();
            },
          ),
          IconButton(
            tooltip: 'New conversation',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _ai.reset();
              _tts.stop();
              setState(_msgs.clear);
            },
          ),
        ],
      ),
      body: Column(children: [
        if (_hasKey == false)
          MaterialBanner(
            content: const Text('Add your Gemini API key in Settings → Assistant. Get a free one at aistudio.google.com.'),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
          ),
        Expanded(
          child: _msgs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.auto_awesome, size: 48, color: scheme.primary),
                      const SizedBox(height: 12),
                      const Text('Ask about your day or tell me what to plan.', textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                        for (final t in const [
                          "What's on today?",
                          'Move my next meeting by an hour',
                          'Add a task to call mom tomorrow at 6 pm',
                          'Plan a 30 minute walk this evening',
                        ])
                          ActionChip(label: Text(t), onPressed: () => _send(t)),
                      ]),
                    ]),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  itemCount: _msgs.length + (_busy ? 1 : 0),
                  itemBuilder: (c, i) {
                    if (i == _msgs.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      );
                    }
                    final m = _msgs[i];
                    return Align(
                      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(c).size.width * 0.8),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: m.mine ? scheme.primary : scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(m.text, style: TextStyle(color: m.mine ? scheme.onPrimary : scheme.onSurface)),
                      ),
                    );
                  },
                ),
        ),
        if (_listening)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(_partial.isEmpty ? 'Listening…' : _partial,
                style: TextStyle(color: scheme.primary, fontStyle: FontStyle.italic)),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (t) => _send(t),
                  decoration: InputDecoration(
                    hintText: 'Type or tap the mic',
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Send',
                icon: const Icon(Icons.send),
                onPressed: _busy ? null : () => _send(_input.text),
              ),
              IconButton.filled(
                tooltip: _listening ? 'Stop listening' : 'Talk',
                icon: Icon(_listening ? Icons.stop : Icons.mic),
                onPressed: _busy ? null : _listen,
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
