public enum EditVideoTool { case enhance }
public struct EditVideoTint: Equatable {
    public init() {}
    var isDefault: Bool { true }
}
public enum EditVideoOrientation { case up }
public struct EditImageDrawTouch: Equatable {}
public struct EditImageCanvasEntity: Equatable {}
public struct EditVideoQuality: Equatable {}
enum EditVideoExport { static let epsilon = 0.001 }
