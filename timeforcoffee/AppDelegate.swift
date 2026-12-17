//
//  AppDelegate.swift
//  timeforcoffee
//
//  Created by Christian Stocker on 13.09.14.
//  Copyright (c) 2014 Christian Stocker. All rights reserved.
//

import UIKit
import timeforcoffeeKit
import CoreLocation
import CoreSpotlight
import MobileCoreServices
import CoreData
import WatchConnectivity
import Intents
import WidgetKit
import UserNotifications


@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {

    // set by the SceneDelegate when the scene connects
    var window: UIWindow?

    // when the app starts from scratch, we can't move to favorites
    //  from the AppDelegate but have to do it later in the ViewController
    //
    var startedWithShortcut: String?
    fileprivate var visits: TFCVisits?
    fileprivate let localUserDefaults: UserDefaults? = UserDefaults(suiteName: "ch.opendata.timeforcoffee.local")

    var stationsUpdate:TFCStationsUpdate? = nil
    enum ShortcutIdentifier: String {
        case favorites
        case search
        case station

        // MARK: Initializers

        init?(fullType: String) {
            guard let last = fullType.components(separatedBy: ".").last else { return nil }

            self.init(rawValue: last)
        }

        // MARK: Properties

        var type: String {
            return Bundle.main.bundleIdentifier! + ".\(self.rawValue)"
        }
    }
    
    deinit {
        self.stationsUpdate = nil
    }
    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        DLog("WARNING: applicationDidReceiveMemoryWarning", toFile: true)
        TFCFavorites.sharedInstance.clearStationCache()
        TFCDataStore.sharedInstance.saveContext()
    }
    
    override init() {
        super.init()
        var version = self.localUserDefaults?.integer(forKey: "applicationVersion")
        if version == nil { version = 0}
        if let version = version {
            if version < 4 {
                if version < 3 {
                    CSSearchableIndex.default().deleteAllSearchableItems()

                    INInteraction.deleteAll(completion: { (error: Error?) in
                        TFCFavorites.sharedInstance.donateDefaultIntents()
                    })
                } else {
                    TFCFavorites.sharedInstance.donateDefaultIntents(force: true)
                }
                self.localUserDefaults?.set(4, forKey: "applicationVersion")
            }
        }
        TFCFavorites.sharedInstance.donateDefaultIntents()
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {

        // Override point for customization after application launch.
        // The shortcut item, URL or user activity the app was launched with arrives in the SceneDelegate.

        if (TFCDataStore.sharedInstance.complicationEnabled()) {
            self.visits = TFCVisits(callback: self.receivedNewVisit)
        } else {
            let loc = CLLocationManager()
            DLog("CLLocationManager()")
            if loc.monitoredRegions.count > 0 {
                //delete all geofences, we don't need them if no complications
                for region in loc.monitoredRegions {
                    if let circularRegion = region as? CLCircularRegion {
                        loc.stopMonitoring(for: circularRegion)
                    }
                }

            }
        }
        #if DEBUG
            if (self.visits?.willReceive() == true) {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        #endif

        DispatchQueue.global(qos:  DispatchQoS.QoSClass.utility).async {
    
            
            
            
            TFCDataStore.sharedInstance.registerWatchConnectivity()
            TFCDataStore.sharedInstance.registerForNotifications()
            TFCDataStore.sharedInstance.synchronize()
            #if DEBUG
                let noti = TFCNotification()
                TFCDataStore.sharedInstance.localNotificationCallback = noti.send
            #endif




            if let lO = launchOptions?[UIApplication.LaunchOptionsKey.location] {
                DLog("app launched with UIApplicationLaunchOptionsLocationKey: \(lO)", toFile: true)
            }

        }
        return true
    }

    func receivedNewVisit(_ text: String) {
        #if DEBUG_NOTIFICATION
            let noti = TFCNotification()
            noti.send(text)
        #endif
    }


    // The active / inactive / background / foreground events are handled in the SceneDelegate.

    func applicationWillTerminate(_ application: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
        let state = UIApplication.shared.applicationState
        let stateString:String
        if state == .background {
            stateString = "Background"
        } else if state == .active {
            stateString = "Active"
        } else if state == .inactive {
            stateString = "Inactive"
        } else {
            stateString = "Unknown \(state.rawValue)"
        }
        DLog("applicationWillTerminate. State \(stateString)", toFile: true, sync: true)
        TFCDataStore.sharedInstance.saveContext()
    }

    fileprivate func openFavorites() {
        // Handle shortcut 1 (static).
        if let rootView = self.window?.rootViewController as! UINavigationController? {
            rootView.dismiss(animated: false, completion: nil)
            rootView.popToRootViewController(animated: true)
            if let pagedView:PagedStationsViewController = rootView.viewControllers.first as! PagedStationsViewController? {
                pagedView.moveToFavorites()
            }
        }
    }
    
    func handleShortCutItem(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        // Verify that the provided `shortcutItem`'s `type` is one handled by the application.
        var handled = false
        guard ShortcutIdentifier(fullType: shortcutItem.type) != nil else { return false }

        guard let shortCutType = shortcutItem.type as String? else { return false }
        startedWithShortcut = shortCutType
        switch (shortCutType) {
        case ShortcutIdentifier.favorites.type:
            openFavorites()
            handled = true
            break
        case ShortcutIdentifier.search.type:
            // Handle shortcut 2 (static).
            if let rootView = self.window?.rootViewController as! UINavigationController? {
                rootView.dismiss(animated: false, completion: nil)
                rootView.popToRootViewController(animated: true)
                if let pagedView:PagedStationsViewController = rootView.viewControllers.first as! PagedStationsViewController? {
                   pagedView.searchClicked()
                }
            }
            handled = true
            break
        case ShortcutIdentifier.station.type:
            // Handle shortcut 3 (dynamic).
            handled = true
            if let ua: [String: String] = shortcutItem.userInfo as? [String: String] {
                if (ua["st_id"] != nil) {
                    if let station = TFCStation.initWithCache(ua) {
                        popUpStation(station)
                    }
                }
            }

            break
        default:
            break
        }
        return handled

    }


    @discardableResult
    func handleOpen(_ url: URL) -> Bool {

        if (url.host == "nearby") {
            if let rootView = self.window?.rootViewController as! UINavigationController? {
                rootView.dismiss(animated: false, completion: nil)
                rootView.popToRootViewController(animated: false)
                if let pagedView:PagedStationsViewController = rootView.viewControllers.first as! PagedStationsViewController? {
                    pagedView.moveToNearbyStations()
                }
            }
        } else if (url.host == "x-callback-url") {
            let cb = TFCXCallback()
            var queryStrings:[String:String] = [:]
            queryStrings = TFCXCallback.getQueryParameters(url)
            if queryStrings["method"] == nil {
                queryStrings["method"] = url.path
            }
            let xErrorUrl =  queryStrings["x-error"]
            if let xCallbackUrl = queryStrings["x-success"] {
                func callUrl(_ error: String?, _ cbObject: TFCXCallbackObject) {
                    if let error = error {
                        if let callBackUrl = URL(string: "\(xErrorUrl ?? "")?errorMessage=\(error)") {
                            DLog("Call x-callback-url with error: \(callBackUrl)?errorMessage=\(error)")
                            DispatchQueue.main.async {
                                UIApplication.shared.open(callBackUrl, options: [:], completionHandler: nil)
                                DLog("Called x-callback-url with error")
                            }
                        }
                        return
                    }
                    
                    var components = URLComponents()
                    
                    
                    components.queryItems = cbObject.getParams().map {
                        URLQueryItem(name: $0, value: $1)
                    }
                    
                    if let callBackUrl = URL(string: "\(xCallbackUrl)\(components.url?.absoluteString ?? "")") {
                        DLog("Call x-callback-url: \(callBackUrl)")
                        DispatchQueue.main.async {
                            UIApplication.shared.open(callBackUrl, options: [:], completionHandler: nil)
                            DLog("Called x-callback-url")
                        }
                    }
                }
                cb.handleCall(queryStrings: queryStrings, callback: callUrl)
            }
        

        } else if (url.host == "favorites") {
            openFavorites()
        } else if (url.host == "closest") {
            openClosestStation()
        } else if (url.host == "station" && url.query != nil) {
         
            let queryStrings = TFCXCallback.getQueryParameters(url)
            if let name = queryStrings["name"] as String? {
                var Clocation: CLLocation? = nil
                if (queryStrings["lat"] != nil) {
                    Clocation = CLLocation(latitude: NSString(string: queryStrings["lat"]!).doubleValue, longitude: NSString(string: queryStrings["long"]!).doubleValue)
                }
                if let station = TFCStation.initWithCache(name, id: queryStrings["id"]!, coord: Clocation) {
                    popUpStation(station)
                }
            }
        }
        return true
    }

    
    @discardableResult
    func handleUserActivity(_ userActivity: NSUserActivity) -> Bool {

        if userActivity.activityType == "ch.opendata.timeforcoffee.station" {
            if let ua: [String: String] = userActivity.userInfo as? [String: String] {
                if (ua["st_id"] != nil) {
                    if let station = TFCStation.initWithCache(ua) {
                        popUpStation(station)
                    }
                }
            }
            
        }
        if userActivity.activityType == CSSearchableItemActionType {
            // This activity represents an item indexed using Core Spotlight, so restore the context related to the unique identifier.
            // Note that the unique identifier of the Core Spotlight item is set in the activity’s userInfo property for the key CSSearchableItemActivityIdentifier.
            if let uniqueIdentifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
                // Next, find and open the item specified by uniqueIdentifer.
                if let station = TFCStation.initWithCache("", id: uniqueIdentifier, coord: nil) {
                    popUpStation(station)
                }
            }
        }
        if (userActivity.interaction?.intent is NextDeparturesIntent) {
            if let intent = userActivity.interaction?.intent as? NextDeparturesIntent {
              if let st_id = intent.stationObj?.identifier {
                    let name:String
                    if let stationName = intent.stationObj?.displayString {
                        name = stationName
                    } else {
                        name = ""
                    }
                    if let station = TFCStation.initWithCache(name, id: st_id, coord: nil) {
                        popUpStation(station)
                    }
                } else {
                   openClosestStation()
                }
            }
        }
        return true

    }

    fileprivate func openClosestStation() {
        func stationsUpdateCompletion(stations:TFCStations?, error: String?, context: Any?) {
            if let stations = stations {
                if let station = stations.getStation(0) {
                    DispatchQueue.main.async {
                        self.popUpStation(station)
                    }
                }
            }
        }
        self.stationsUpdate = TFCStationsUpdate(completion: stationsUpdateCompletion)
        self.stationsUpdate?.update(maxStations: 1)
    }


    fileprivate func popUpStation(_ station: TFCStation) {
        let rootView = self.window?.rootViewController as! UINavigationController
        let detailViewController = rootView.storyboard?.instantiateViewController(withIdentifier: "DeparturesViewController") as! DeparturesViewController

        viewRoot()
        detailViewController.setStation(station: station)
        rootView.pushViewController(detailViewController, animated: false)

    }
    
    fileprivate func viewRoot() {
        let rootView = self.window?.rootViewController as! UINavigationController
        rootView.dismiss(animated: false, completion: nil)
        rootView.popToRootViewController(animated: false)
    }



    func application(_ application: UIApplication, didReceive notification: UILocalNotification) {
        #if DEBUG
            if (application.applicationState == .active) {

                let alert = UIAlertController(title: "Notification", message: notification.alertBody, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Ok", style: .default))

                let rootView = self.window?.rootViewController as! UINavigationController
                rootView.present(alert, animated: false, completion: nil)
            }
        #endif

    }
}

// The app uses the UIScene life cycle: an app built with the iOS 27 SDK does not launch without it.
// UIKit then no longer tells the AppDelegate about active / background changes, URLs, user activities
// and shortcut items. They arrive here; the handling itself stays in the AppDelegate.
// The scene is declared in Info.plist (UIApplicationSceneManifest), which also names the storyboard.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    // created by UIKit from the storyboard before scene(_:willConnectTo:options:) is called
    var window: UIWindow?

    // what the app was launched with, handled once the scene is active and the UI is up
    fileprivate var launchShortcutItem: UIApplicationShortcutItem?
    fileprivate var launchURLs: [URL] = []
    fileprivate var launchUserActivities: [NSUserActivity] = []

    fileprivate var appDelegate: AppDelegate? {
        return UIApplication.shared.delegate as? AppDelegate
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        appDelegate?.window = self.window
        launchShortcutItem = connectionOptions.shortcutItem
        launchURLs = connectionOptions.urlContexts.map { $0.url }
        launchUserActivities = Array(connectionOptions.userActivities)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        guard let appDelegate = appDelegate else { return }
        if let shortcutItem = launchShortcutItem {
            launchShortcutItem = nil
            let _ = appDelegate.handleShortCutItem(shortcutItem)
        }
        let urls = launchURLs
        launchURLs = []
        for url in urls {
            appDelegate.handleOpen(url)
        }
        let userActivities = launchUserActivities
        launchUserActivities = []
        for userActivity in userActivities {
            appDelegate.handleUserActivity(userActivity)
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        TFCDataStore.sharedInstance.synchronize()

        // Reload widget timelines when app becomes inactive
        WidgetCenter.shared.reloadAllTimelines()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        TFCDataStore.sharedInstance.saveContext()

        // Reload widget timelines when app goes to background
        WidgetCenter.shared.reloadAllTimelines()
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // also called on launch, unlike applicationWillEnterForeground
        TFCDataStore.sharedInstance.synchronize()

        // Reload widget timelines when app comes to foreground
        WidgetCenter.shared.reloadAllTimelines()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            appDelegate?.handleOpen(context.url)
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        appDelegate?.handleUserActivity(userActivity)
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(appDelegate?.handleShortCutItem(shortcutItem) ?? false)
    }
}
