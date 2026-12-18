import 'package:material_ui/material_ui.dart';

const ink = Color(0xff132e48),
    teal = Color(0xff006c73),
    mint = Color(0xff8ef1dc);
const paper = Color(0xfff3f7fa),
    muted = Color(0xff4d6276),
    line = Color(0xffdde7ee);
const pale = Color(0xffdef5f3),
    red = Color(0xffad2c35),
    rose = Color(0xffffeaeb);
const gold = Color(0xffffce80),
    amber = Color(0xff874906),
    sand = Color(0xfffff3dc);
const blue = Color(0xff365c9b), sky = Color(0xffe7efff);
const gap = SizedBox(height: 16), small = SizedBox(height: 8);
const body = TextStyle(color: ink, fontSize: 16, height: 1.4);
const note = TextStyle(color: muted, fontSize: 15, height: 1.4);
const title = TextStyle(
  color: ink,
  fontSize: 20,
  height: 1.25,
  fontWeight: FontWeight.w700,
  letterSpacing: -.4,
);
const strong = TextStyle(
  color: ink,
  fontSize: 17,
  height: 1.28,
  fontWeight: FontWeight.w700,
  letterSpacing: -.2,
);
const rule = Divider(height: 30, thickness: 1, color: line);

ThemeData sightwayTheme() {
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const buttonText = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: -.15,
  );
  return ThemeData(
    useMaterial3: true,
    scaffoldBackgroundColor: paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
      primary: teal,
      onPrimary: Colors.white,
      surface: Colors.white,
      onSurface: ink,
      error: red,
      outline: muted,
    ),
    textTheme: ThemeData.light().textTheme.apply(
      bodyColor: ink,
      displayColor: ink,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: paper,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: title,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 56),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
        textStyle: buttonText,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
        textStyle: buttonText,
        side: const BorderSide(color: teal, width: 1.4),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    dividerColor: line,
  );
}

Widget heading(String text, {TextStyle style = title}) =>
    Semantics(header: true, child: Text(text, style: style));
Widget card(
  List<Widget> children, {
  Color color = Colors.white,
  double pad = 18,
}) => Container(
  padding: EdgeInsets.all(pad),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: color == Colors.white ? line : color),
    boxShadow: color == Colors.white
        ? const [
            BoxShadow(
              color: Color(0x05132e48),
              offset: Offset(0, 4),
              blurRadius: 10,
            ),
          ]
        : null,
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);

Widget badge(
  IconData icon, {
  Color color = teal,
  Color fill = pale,
  double size = 46,
}) => Container(
  width: size,
  height: size,
  decoration: BoxDecoration(
    color: fill,
    borderRadius: BorderRadius.circular(size * .32),
  ),
  child: Icon(icon, size: size * .56, color: color),
);

Widget info(String text, {bool warning = false, IconData? icon}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Icon(
        icon ??
            (warning
                ? Icons.error_outline_rounded
                : Icons.info_outline_rounded),
        size: 21,
        color: warning ? red : muted,
      ),
    ),
    const SizedBox(width: 10),
    Expanded(
      child: Text(text, style: note.copyWith(color: warning ? red : muted)),
    ),
  ],
);

Widget action(
  String label,
  IconData icon,
  VoidCallback? onTap, {
  bool outline = false,
  Color? background,
  Color? foreground,
  Key? key,
}) {
  final child = Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 24),
      const SizedBox(width: 9),
      Flexible(child: Text(label, textAlign: TextAlign.center)),
    ],
  );
  if (outline) return OutlinedButton(key: key, onPressed: onTap, child: child);
  return FilledButton(
    key: key,
    onPressed: onTap,
    style: FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
    ),
    child: child,
  );
}

Widget entry(
  String name,
  String description,
  IconData icon,
  VoidCallback onTap, {
  Color color = teal,
  Color fill = pale,
  Key? key,
}) => Material(
  color: Colors.white,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(18),
    side: const BorderSide(color: line),
  ),
  clipBehavior: Clip.antiAlias,
  child: InkWell(
    key: key,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      child: Row(
        children: [
          badge(icon, color: color, fill: fill),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: strong),
                const SizedBox(height: 3),
                Text(description, style: note.copyWith(fontSize: 14)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ],
      ),
    ),
  ),
);

Widget sectionLabel(String name) => Padding(
  padding: const EdgeInsets.only(top: 24, bottom: 12),
  child: heading(name),
);
Widget metric(String name, String value, {Color color = ink}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: MergeSemantics(
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(name, style: note),
        Text(value, style: strong.copyWith(fontSize: 16, color: color)),
      ],
    ),
  ),
);

Widget scrollPage(List<Widget> children, {String? id}) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 630),
    child: SingleChildScrollView(
      key: id == null ? null : PageStorageKey(id),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  ),
);

class PageShell extends StatelessWidget {
  final String label;
  final List<Widget> children;
  const PageShell(this.label, this.children, {super.key});
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(20) > 26;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: large ? 88 : 60,
        titleSpacing: 4,
        title: Text(
          label,
          maxLines: 2,
          style: title.copyWith(fontSize: large ? 16 : 20),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(child: scrollPage(children)),
    );
  }
}

Future<void> open(BuildContext context, Widget page) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

Future<bool> confirm(
  BuildContext context,
  String title,
  String description,
  String label,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(description, style: body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label, style: const TextStyle(color: red)),
          ),
        ],
      ),
    ) ??
    false;
