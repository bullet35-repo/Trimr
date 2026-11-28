class TextAppearance {
  const TextAppearance(
      {this.font = 'sans-serif',
      this.bold = true,
      this.italic = false,
      this.background = false});
  final String font;
  final bool bold, italic, background;
  Map<String, dynamic> toJson() =>
      {'font': font, 'bold': bold, 'italic': italic, 'background': background};
  factory TextAppearance.fromJson(Map<String, dynamic> json) {
    final font = json['font'] as String? ?? 'sans-serif';
    if (!['sans-serif', 'serif', 'monospace'].contains(font)) {
      throw const FormatException('Unknown text font.');
    }
    return TextAppearance(
        font: font,
        bold: json['bold'] as bool? ?? true,
        italic: json['italic'] as bool? ?? false,
        background: json['background'] as bool? ?? false);
  }
}
