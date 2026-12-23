/// Che cosa c'e' in un punto del pavimento. La differenza conta: un fantasma puo'
/// attraversare un divano, mai un muro, o esce dalla stanza e rientra da dove vuole.
public enum FloorKind: Sendable, Equatable { case free, furniture, wall }
