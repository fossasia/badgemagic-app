/// Display brightness levels supported by the classic LED name badges.
///
/// The badge firmware reads the brightness from byte 5 of the protocol
/// header. `0x00` keeps the LEDs at full brightness, and the other values
/// dim them. 100%, 75% and 50% match the `--brightness` option of the
/// led-name-badge-ls32 Python tool. For 25% the Python tool uses 0x40, but
/// hardware testing in PR #1569 showed pixel distortion with it, so 0x30 is
/// used instead.
enum BadgeBrightness {
  full(100, 0x00),
  threeQuarters(75, 0x10),
  half(50, 0x20),
  quarter(25, 0x30);

  const BadgeBrightness(this.percent, this.headerValue);

  /// Brightness as shown to the user, in percent.
  final int percent;

  /// Value written to byte 5 of the protocol header.
  final int headerValue;

  /// Returns the level stored under [name], or [full] when [name] is null
  /// or unknown.
  static BadgeBrightness fromName(String? name) {
    return BadgeBrightness.values.firstWhere(
      (level) => level.name == name,
      orElse: () => BadgeBrightness.full,
    );
  }
}
