import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const Pointeuse42App());
}

// ════════════════════════════════════════
//  MODÈLES
// ════════════════════════════════════════
class Session {
  final DateTime start;
  final DateTime end;

  Session({required this.start, required this.end});

  Duration get duration => end.difference(start);

  Map<String, dynamic> toJson() => {
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
  };

  factory Session.fromJson(Map<String, dynamic> j) => Session(
    start: DateTime.fromMillisecondsSinceEpoch(j['start']),
    end: DateTime.fromMillisecondsSinceEpoch(j['end']),
  );
}

// ════════════════════════════════════════
//  STORAGE
// ════════════════════════════════════════
class Storage {
  static const _sessionsKey = 'sessions_v1';
  static const _currentKey = 'current_v1';

  static Future<List<Session>> loadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionsKey);
    if (raw == null) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Session.fromJson(e)).toList();
  }

  static Future<void> saveSessions(List<Session> sessions) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _sessionsKey,
      jsonEncode(sessions.map((s) => s.toJson()).toList()),
    );
  }

  static Future<DateTime?> loadCurrent() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt(_currentKey);
    if (v == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(v);
  }

  static Future<void> saveCurrent(DateTime? dt) async {
    final prefs = await SharedPreferences.getInstance();
    if (dt == null) {
      await prefs.remove(_currentKey);
    } else {
      await prefs.setInt(_currentKey, dt.millisecondsSinceEpoch);
    }
  }
}

// ════════════════════════════════════════
//  HELPERS
// ════════════════════════════════════════
String formatHms(Duration d) {
  final h = d.inHours.toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}

String formatHm(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  return '${h}h ${m}m';
}

String dateKey(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

// ════════════════════════════════════════
//  APP
// ════════════════════════════════════════
class Pointeuse42App extends StatelessWidget {
  const Pointeuse42App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '42 Pointeuse',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0E14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00BABC),
          surface: Color(0xFF111820),
        ),
      ),
      home: const HomePage(),
    );
  }
}

// ════════════════════════════════════════
//  HOME PAGE
// ════════════════════════════════════════
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  List<Session> _sessions = [];
  DateTime? _currentStart;
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final sessions = await Storage.loadSessions();
    final current = await Storage.loadCurrent();
    setState(() {
      _sessions = sessions;
      _currentStart = current;
    });
  }

  Future<void> _togglePunch() async {
    if (_currentStart == null) {
      // CLOCK IN
      final start = DateTime.now();
      setState(() => _currentStart = start);
      await Storage.saveCurrent(start);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Pointé — bonne session !'),
            backgroundColor: Color(0xFF1a2230),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } else {
      // CLOCK OUT
      final end = DateTime.now();
      final session = Session(start: _currentStart!, end: end);
      if (session.duration.inSeconds < 5) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('⚠️ Session trop courte')));
        return;
      }
      setState(() {
        _sessions.add(session);
        _currentStart = null;
      });
      await Storage.saveSessions(_sessions);
      await Storage.saveCurrent(null);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🏁 Session : ${formatHm(session.duration)}'),
            backgroundColor: const Color(0xFF1a2230),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Duration _todayTotal() {
    final today = dateKey(_now);
    var total = _sessions
        .where((s) => dateKey(s.start) == today)
        .fold(Duration.zero, (acc, s) => acc + s.duration);
    if (_currentStart != null && dateKey(_currentStart!) == today) {
      total += _now.difference(_currentStart!);
    }
    return total;
  }

  Duration _monthTotal(int year, int month) {
    var total = _sessions
        .where((s) => s.start.year == year && s.start.month == month)
        .fold(Duration.zero, (acc, s) => acc + s.duration);
    if (_currentStart != null &&
        _currentStart!.year == year &&
        _currentStart!.month == month) {
      total += _now.difference(_currentStart!);
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildNav(),
            Expanded(
              child: _tab == 0
                  ? _PunchPage(
                      now: _now,
                      currentStart: _currentStart,
                      todayTotal: _todayTotal(),
                      monthTotal: _monthTotal(_now.year, _now.month),
                      onToggle: _togglePunch,
                    )
                  : _StatsPage(
                      sessions: _sessions,
                      currentStart: _currentStart,
                      now: _now,
                      monthTotalFn: _monthTotal,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNav() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A0E14).withOpacity(.9),
        border: const Border(bottom: BorderSide(color: Color(0x2600BABC))),
      ),
      child: Row(
        children: [
          _NavBtn(
            label: '⏱ Pointer',
            active: _tab == 0,
            onTap: () => setState(() => _tab = 0),
          ),
          _NavBtn(
            label: '📊 Stats',
            active: _tab == 1,
            onTap: () => setState(() => _tab = 1),
          ),
        ],
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _NavBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: active ? const Color(0x1000BABC) : Colors.transparent,
            border: Border(
              bottom: BorderSide(
                color: active ? const Color(0xFF00BABC) : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              letterSpacing: 1.2,
              color: active ? const Color(0xFF00BABC) : const Color(0xFF4A6080),
            ),
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════
//  PAGE POINTAGE
// ════════════════════════════════════════
class _PunchPage extends StatelessWidget {
  final DateTime now;
  final DateTime? currentStart;
  final Duration todayTotal;
  final Duration monthTotal;
  final VoidCallback onToggle;

  const _PunchPage({
    required this.now,
    required this.currentStart,
    required this.todayTotal,
    required this.monthTotal,
    required this.onToggle,
  });

  static const _days = [
    'Dimanche',
    'Lundi',
    'Mardi',
    'Mercredi',
    'Jeudi',
    'Vendredi',
    'Samedi',
  ];
  static const _months = [
    'janvier',
    'février',
    'mars',
    'avril',
    'mai',
    'juin',
    'juillet',
    'août',
    'septembre',
    'octobre',
    'novembre',
    'décembre',
  ];

  bool get _clockedIn => currentStart != null;

  @override
  Widget build(BuildContext context) {
    final sessionDuration = _clockedIn
        ? now.difference(currentStart!)
        : Duration.zero;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Logo
          Column(
            children: [
              const Text(
                'ÉCOLE',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  letterSpacing: 4,
                  color: Color(0xFF4A6080),
                ),
              ),
              const Text(
                '42',
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF00BABC),
                  height: 1,
                ),
              ),
            ],
          ),

          // Clock
          Column(
            children: [
              Text(
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 52,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${_days[now.weekday % 7]} ${now.day} ${_months[now.month - 1]} ${now.year}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: Color(0xFF4A6080),
                  letterSpacing: 1,
                ),
              ),
            ],
          ),

          // Status badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _clockedIn
                    ? const Color(0xFF39D353)
                    : const Color(0xFF4A6080),
              ),
              color: _clockedIn
                  ? const Color(0x1539D353)
                  : const Color(0x154A6080),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _clockedIn
                        ? const Color(0xFF39D353)
                        : const Color(0xFF4A6080),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _clockedIn ? 'En session' : 'Hors campus',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    letterSpacing: 1.5,
                    color: _clockedIn
                        ? const Color(0xFF39D353)
                        : const Color(0xFF4A6080),
                  ),
                ),
              ],
            ),
          ),

          // Session timer
          AnimatedOpacity(
            opacity: _clockedIn ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 400),
            child: Column(
              children: [
                const Text(
                  'SESSION EN COURS',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: Color(0xFF4A6080),
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formatHms(sessionDuration),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF00BABC),
                  ),
                ),
              ],
            ),
          ),

          // Punch button
          GestureDetector(
            onTap: onToggle,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _clockedIn
                    ? const Color(0x1A39D353)
                    : const Color(0xFF1A2230),
                border: Border.all(
                  color: _clockedIn
                      ? const Color(0xFF39D353)
                      : const Color(0xFF00BABC),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color:
                        (_clockedIn
                                ? const Color(0xFF39D353)
                                : const Color(0xFF00BABC))
                            .withOpacity(.2),
                    blurRadius: 30,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _clockedIn ? '🔴' : '🟢',
                    style: const TextStyle(fontSize: 40),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _clockedIn ? 'DÉPOINTER' : 'POINTER',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      letterSpacing: 2,
                      color: _clockedIn
                          ? const Color(0xFF39D353)
                          : const Color(0xFF4A6080),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Today / Month strip
          Row(
            children: [
              _StripCard(label: "Aujourd'hui", value: formatHm(todayTotal)),
              const SizedBox(width: 12),
              _StripCard(label: 'Ce mois', value: formatHm(monthTotal)),
            ],
          ),
        ],
      ),
    );
  }
}

class _StripCard extends StatelessWidget {
  final String label;
  final String value;
  const _StripCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF111820),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x1A00BABC)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                color: Color(0xFF4A6080),
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════
//  PAGE STATS
// ════════════════════════════════════════
class _StatsPage extends StatefulWidget {
  final List<Session> sessions;
  final DateTime? currentStart;
  final DateTime now;
  final Duration Function(int, int) monthTotalFn;

  const _StatsPage({
    required this.sessions,
    required this.currentStart,
    required this.now,
    required this.monthTotalFn,
  });

  @override
  State<_StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<_StatsPage> {
  late int _year;
  late int _month;

  static const _monthNames = [
    'Janvier',
    'Février',
    'Mars',
    'Avril',
    'Mai',
    'Juin',
    'Juillet',
    'Août',
    'Septembre',
    'Octobre',
    'Novembre',
    'Décembre',
  ];
  static const _dayNames = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  static const _daysFull = [
    'Lundi',
    'Mardi',
    'Mercredi',
    'Jeudi',
    'Vendredi',
    'Samedi',
    'Dimanche',
  ];

  @override
  void initState() {
    super.initState();
    _year = widget.now.year;
    _month = widget.now.month;
  }

  void _changeMonth(int dir) {
    setState(() {
      _month += dir;
      if (_month < 1) {
        _month = 12;
        _year--;
      }
      if (_month > 12) {
        _month = 1;
        _year++;
      }
    });
  }

  Map<String, Duration> _byDay() {
    final map = <String, Duration>{};
    for (final s in widget.sessions) {
      if (s.start.year == _year && s.start.month == _month) {
        final k = dateKey(s.start);
        map[k] = (map[k] ?? Duration.zero) + s.duration;
      }
    }
    if (widget.currentStart != null &&
        widget.currentStart!.year == _year &&
        widget.currentStart!.month == _month) {
      final k = dateKey(widget.currentStart!);
      map[k] =
          (map[k] ?? Duration.zero) +
          widget.now.difference(widget.currentStart!);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final byDay = _byDay();
    final totalMs = byDay.values.fold(Duration.zero, (a, v) => a + v);
    final days = byDay.length;
    final avgMs = days > 0
        ? Duration(microseconds: totalMs.inMicroseconds ~/ days)
        : Duration.zero;
    final bestMs = byDay.values.isEmpty
        ? Duration.zero
        : byDay.values.reduce((a, b) => a > b ? a : b);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Month selector
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF111820),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x1A00BABC)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(
                    Icons.chevron_left,
                    color: Color(0xFF00BABC),
                  ),
                ),
                Text(
                  '${_monthNames[_month - 1]} $_year',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 14,
                    letterSpacing: 1,
                    color: Colors.white,
                  ),
                ),
                IconButton(
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(
                    Icons.chevron_right,
                    color: Color(0xFF00BABC),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Stats grid
          _sectionTitle('Résumé'),
          const SizedBox(height: 12),
          _StatCard(
            label: 'Total du mois',
            value: formatHm(totalMs),
            accent: true,
            sub: '$days jour${days != 1 ? "s" : ""} de présence',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatCard(label: 'Moy. / jour', value: formatHm(avgMs)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatCard(
                  label: 'Meilleure journée',
                  value: formatHm(bestMs),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Calendar
          _sectionTitle('Calendrier'),
          const SizedBox(height: 12),
          _buildCalendar(byDay),
          const SizedBox(height: 24),

          // History
          _sectionTitle('Historique'),
          const SizedBox(height: 12),
          _buildHistory(byDay),
        ],
      ),
    );
  }

  Widget _sectionTitle(String t) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        t.toUpperCase(),
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          letterSpacing: 3,
          color: Color(0xFF00BABC),
        ),
      ),
      const SizedBox(height: 8),
      Container(height: 1, color: const Color(0x1A00BABC)),
    ],
  );

  Widget _buildCalendar(Map<String, Duration> byDay) {
    final daysInMonth = DateTime(_year, _month + 1, 0).day;
    final firstWeekday = DateTime(_year, _month, 1).weekday; // 1=Mon
    final maxDuration = byDay.values.isEmpty
        ? const Duration(hours: 1)
        : byDay.values.reduce((a, b) => a > b ? a : b);

    return Column(
      children: [
        Row(
          children: _dayNames
              .map(
                (d) => Expanded(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      color: Color(0xFF4A6080),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
          ),
          itemCount: (firstWeekday - 1) + daysInMonth,
          itemBuilder: (ctx, i) {
            if (i < firstWeekday - 1) return const SizedBox();
            final day = i - (firstWeekday - 1) + 1;
            final k =
                '$_year-${_month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
            final isToday =
                widget.now.year == _year &&
                widget.now.month == _month &&
                widget.now.day == day;
            final dur = byDay[k];
            final ratio = dur != null
                ? dur.inSeconds / maxDuration.inSeconds
                : 0.0;

            Color bg = const Color(0xFF111820);
            if (dur != null) {
              if (ratio < .25)
                bg = const Color(0x1F00BABC);
              else if (ratio < .5)
                bg = const Color(0x4000BABC);
              else if (ratio < .75)
                bg = const Color(0x6B00BABC);
              else
                bg = const Color(0xA600BABC);
            }

            return Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isToday
                      ? const Color(0xFF00BABC)
                      : const Color(0x0F00BABC),
                ),
              ),
              child: Center(
                child: Text(
                  '$day',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9,
                    color: isToday
                        ? const Color(0xFF00BABC)
                        : (dur != null
                              ? Colors.white
                              : const Color(0xFF4A6080)),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildHistory(Map<String, Duration> byDay) {
    if (byDay.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(30),
          child: Text(
            'Aucune session ce mois',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: Color(0xFF4A6080),
            ),
          ),
        ),
      );
    }
    final keys = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return Column(
      children: keys.map((k) {
        final dt = DateTime.parse(k);
        final label =
            '${_daysFull[dt.weekday - 1]} ${dt.day} ${_monthNames[dt.month - 1]}';
        final sessionCount = widget.sessions
            .where((s) => dateKey(s.start) == k)
            .length;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF111820),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0x1400BABC)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: Color(0xFF8A9BB0),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$sessionCount session${sessionCount != 1 ? "s" : ""}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10,
                      color: Color(0xFF4A6080),
                    ),
                  ),
                ],
              ),
              Text(
                formatHm(byDay[k]!),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF00BABC),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final bool accent;
  final String? sub;

  const _StatCard({
    required this.label,
    required this.value,
    this.accent = false,
    this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111820),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x1A00BABC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              color: Color(0xFF4A6080),
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: accent ? const Color(0xFF00BABC) : Colors.white,
            ),
          ),
          if (sub != null) ...[
            const SizedBox(height: 4),
            Text(
              sub!,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                color: Color(0xFF4A6080),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
