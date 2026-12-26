/// Light, dark, or whatever the system says.
enum AppTheme { system, light, dark }

/// How code is shown, in every comparison alike.
class CodeView {
  const CodeView({this.size = usual, this.wrap = false, this.spaces = false});
  static const usual = 12.0;

  final double size;
  final bool wrap, spaces;

  CodeView change({double? size, bool? wrap, bool? spaces}) => CodeView(
      size: (size ?? this.size).clamp(8, 28), wrap: wrap ?? this.wrap, spaces: spaces ?? this.spaces);

  @override
  bool operator ==(Object other) =>
      other is CodeView && other.size == size && other.wrap == wrap && other.spaces == spaces;

  @override
  int get hashCode => Object.hash(size, wrap, spaces);
}

/// Two files or folders compared before.
typedef RecentPair = ({String left, String right, bool folders});
