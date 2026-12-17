import Foundation

extension RadioStationList {
    /// The 22 starter stations from RangerRadio's `deploy/stations.json` (design internet-radio.md §5.3), with fixed ids.
    public static let starter: [RadioStation] = [
        station(01, "Groove Salad", "https://ice6.somafm.com/groovesalad-128-mp3", "SomaFM, San Francisco: ambient and downtempo"),
        station(02, "DEF CON Radio", "https://ice6.somafm.com/defcon-128-mp3", "SomaFM: music for hacking, the DEF CON year-round channel"),
        station(03, "Drone Zone", "https://ice6.somafm.com/dronezone-128-mp3", "SomaFM: atmospheric, no beats"),
        station(04, "Deep Space One", "https://ice6.somafm.com/deepspaceone-128-mp3", "SomaFM: deep ambient and space music"),
        station(05, "Space Station Soma", "https://ice4.somafm.com/spacestation-128-mp3", "SomaFM: spaced-out ambient and mid-tempo electronica"),
        station(06, "The Trip", "https://ice6.somafm.com/thetrip-128-mp3", "SomaFM: progressive house and trance"),
        station(07, "Beat Blender", "https://ice6.somafm.com/beatblender-128-mp3", "SomaFM: late-night deep house and downtempo"),
        station(08, "cliqhop idm", "https://ice6.somafm.com/cliqhop-128-mp3", "SomaFM: blips, beeps and beats - intelligent dance music"),
        station(09, "Fluid", "https://ice6.somafm.com/fluid-128-mp3", "SomaFM: instrumental hip-hop, close to lo-fi"),
        station(10, "PopTron", "https://ice6.somafm.com/poptron-128-mp3", "SomaFM: electropop and indie dance rock"),
        station(11, "SF 10-33", "https://ice4.somafm.com/sf1033-128-mp3", "SomaFM: ambient music mixed with San Francisco's public-safety radio"),
        station(12, "Christmas Lounge", "https://ice6.somafm.com/christmas-128-mp3", "SomaFM: chilled holiday grooves and classic winter lounge"),
        station(13, "BFF.fm", "https://stream.bff.fm/1/mp3.mp3", "Community radio from San Francisco's Mission"),
        station(14, "KALX 90.7", "https://stream.kalx.berkeley.edu:8443/kalx-128.mp3", "UC Berkeley college radio, anything goes"),
        station(15, "KFJC 89.7", "https://netcast.kfjc.org/kfjc-128k-mp3", "Foothill College radio from Los Altos Hills: deep and eclectic"),
        station(16, "KZSU 90.1", "https://kzsu-streams.stanford.edu/kzsu-1-128.mp3", "Stanford student radio: freeform and adventurous"),
        station(17, "KUSF", "https://listen.kusf.org/stream", "University of San Francisco radio: alternative and local"),
        station(18, "KPFA 94.1", "https://streams.kpfa.org:8443/kpfa", "Listener-sponsored community radio from Berkeley"),
        station(19, "KALW 91.7", "https://kalw.streamguys1.com/kalw", "San Francisco public radio: local news and music"),
        station(20, "KCSM Jazz 91.1", "http://ice7.securenetsystems.net/KCSM2", "Jazz from San Mateo, almost no talk"),
        station(21, "KPOO 89.5", "http://amber.streamguys.com:5220/xstream", "Community radio from the Western Addition: soul, jazz, blues"),
        station(22, "dublab", "https://dublab.out.airtime.pro/dublab_a", "Freeform electronic and experimental radio from Los Angeles"),
    ]

    private static func station(_ number: Int, _ name: String, _ url: String, _ note: String) -> RadioStation {
        let suffix = String(format: "%02d", number)
        return RadioStation(
            id: UUID(uuidString: "52414449-4F00-4000-8000-0000000000\(suffix)")!, name: name, url: URL(string: url)!,
            note: note)
    }
}
