import Intents

@objc(PanelDeviceIntentHandling)
protocol PanelDeviceIntentHandling: NSObjectProtocol {
    @objc(provideDeviceOptionsCollectionForPanelDevice:withCompletion:)
    func provideDevices(for intent: PanelDeviceIntent, completion: @escaping (INObjectCollection<PanelDeviceChoice>?, Error?) -> Void)
    @objc(defaultDeviceForPanelDevice:)
    func defaultDevice(for intent: PanelDeviceIntent) -> PanelDeviceChoice?
}

@objc(PanelDeviceHandler)
final class PanelDeviceHandler: INExtension, PanelDeviceIntentHandling {
    override func handler(for intent: INIntent) -> Any { self }

    func defaultDevice(for intent: PanelDeviceIntent) -> PanelDeviceChoice? {
        PanelDeviceChoice(identifier: "automatic", display: "跟随仪表盘")
    }

    func provideDevices(for intent: PanelDeviceIntent, completion: @escaping (INObjectCollection<PanelDeviceChoice>?, Error?) -> Void) {
        var options = [PanelDeviceChoice(identifier: "automatic", display: "跟随仪表盘")]
        for device in SharedSnapshot.read()?.devices ?? [] {
            options.append(PanelDeviceChoice(identifier: device.id, display: device.tile.name + " · " + device.tile.hub))
        }
        completion(INObjectCollection(items: options), nil)
    }
}
