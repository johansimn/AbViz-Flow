import Foundation

// For local integration testing only. Produces a clock from elapsed time,
// never starts Music or Spotify and never reads any user information.
@main struct Fixture {
    static func main() {
        #if ABVIZ_PREVIEW
        let start=ProcessInfo.processInfo.systemUptime
        let mirror=Mirror("fixture-tab",snapshot:{
            let t=(ProcessInfo.processInfo.systemUptime-start).truncatingRemainder(dividingBy:24)
            let a=t<12,hold=t>=7 && t<12
            let position=hold ? 67.25:(a ? 30+t:t-12)
            return MirrorSnapshot(service:CommandLine.arguments.contains("apple") ? "Apple Music":"Spotify",title:a ? "Fixture A":"Fixture B",artist:"Sync test",track:a ? 1:2,position:position,duration:178,advancing:!hold,playing:!hold,status:hold ? "Paused":"Live",tempo:a ? nil:110,origin:0,meter:4,remaining:hold ? 0:0.28)
        },status:{print($0);fflush(stdout)})
        mirror.start()
        RunLoop.main.run()
        #endif
    }
}
