import Intents

@objc(PanelDeviceChoice)
final class PanelDeviceChoice: INObject {}

@objc(PanelDeviceIntent)
final class PanelDeviceIntent: INIntent {
    @NSManaged var device: PanelDeviceChoice?
}
