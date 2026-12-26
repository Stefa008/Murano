import WebKit

/// Blocks well-known ad and tracking servers when they load inside other sites. WebKit does the matching itself,
/// so pages are never read by the app.
enum Blocker {
    private(set) static var rules: WKContentRuleList?

    // shortcut: a short hand-kept list, switch to a converted EasyList if it misses too much.
    // Raise the version whenever the list changes: compiled lists are cached under this name.
    private static let version = "blocker-2"
    private static let domains = """
        doubleclick.net googlesyndication.com googleadservices.com google-analytics.com googletagmanager.com \
        googletagservices.com adservice.google.com 2mdn.net amazon-adsystem.com adnxs.com adsrvr.org criteo.com criteo.net \
        taboola.com outbrain.com pubmatic.com rubiconproject.com openx.net casalemedia.com indexww.com smartadserver.com \
        adform.net bidswitch.net sharethrough.com teads.tv media.net moatads.com adsafeprotected.com doubleverify.com \
        yieldmo.com 3lift.com gumgum.com sovrn.com lijit.com contextweb.com spotxchange.com advertising.com adroll.com \
        rlcdn.com bluekai.com demdex.net omtrdc.net everesttech.net krxd.net exelator.com agkn.com tapad.com crwdcntrl.net \
        scorecardresearch.com quantserve.com chartbeat.com chartbeat.net hotjar.com fullstory.com mouseflow.com \
        crazyegg.com mixpanel.com amplitude.com segment.io clarity.ms bat.bing.com ads-twitter.com analytics.tiktok.com \
        px.ads.linkedin.com ct.pinterest.com mc.yandex.ru zedo.com popads.net propellerads.com revcontent.com mgid.com \
        adcolony.com applovin.com adjust.com appsflyer.com branch.io kochava.com singular.net unityads.unity3d.com inmobi.com \
        mopub.com smaato.net vungle.com adtelligent.com adkernel.com admanmedia.com betweendigital.com conversantmedia.com \
        dotomi.com emxdgt.com improvedigital.com 360yield.com infolinks.com intentiq.com liadm.com live.rezync.com \
        mathtag.com mediawallahscript.com nativo.com onetag-sys.com permutive.com postrelease.com richaudience.com \
        rfihub.com seedtag.com simpli.fi sitescout.com smaato.com stackadapt.com synacor.com teads.com tribalfusion.com \
        triplelift.com turn.com undertone.com unrulymedia.com w55c.net yieldlab.net yieldlove.com zemanta.com id5-sync.com \
        eyeota.net bounceexchange.com heapanalytics.com inspectlet.com luckyorange.com mouseflow.com parsely.com \
        smartlook.com statcounter.com webtrends.com webtrekk.net xiti.com imrworldwide.com histats.com hs-analytics.net \
        nr-data.net plausible.io matomo.cloud snowplowanalytics.com tealiumiq.com adsco.re exoclick.com juicyads.com \
        trafficjunky.net popcash.net hilltopads.net adcash.com adsterra.com clickadu.com
        """.split(separator: " ")

    private static var json: String {
        var filters = domains.map { "^https?://([^/]+\\.)?" + $0.replacingOccurrences(of: ".", with: "\\.") + "[:/]" }
        // Only the tracking script: the rest of this server is needed to log in with Facebook.
        filters.append("^https?://connect\\.facebook\\.net/.*/fbevents\\.js")
        let rules = filters.map { ["trigger": ["url-filter": $0, "load-type": ["third-party"]], "action": ["type": "block"]] }
        return String(data: try! JSONSerialization.data(withJSONObject: rules), encoding: .utf8)!
    }

    /// Compiled once, then read from disk.
    static func load(then done: @escaping () -> Void) {
        let store = WKContentRuleListStore.default()!
        store.lookUpContentRuleList(forIdentifier: version) { found, _ in
            if let found = found { rules = found; return done() }
            store.compileContentRuleList(forIdentifier: version, encodedContentRuleList: json) { compiled, error in
                if let error = error { NSLog("Murano could not prepare the ad blocker: \(error)") }
                rules = compiled
                done()
            }
        }
    }

    static func apply(to webView: WKWebView, host: String?) {
        guard let rules = rules else { return }
        let controller = webView.configuration.userContentController
        controller.remove(rules)
        if Settings.blocksTrackers, !Settings.unblockedSites.contains(host ?? "") { controller.add(rules) }
    }
}
