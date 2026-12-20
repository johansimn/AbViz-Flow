#if os(macOS)
// The Mac's sheet. The iPhone's is in ios/Sources/PhoneApp.swift.
import SwiftUI

struct LinkForm:View {
    @ObservedObject var p:Player
    @FocusState private var field:Bool
    private var link:TrackLink? {TrackLink(p.linkText)}
    private var instruction:String {
        if p.linkText.isEmpty{return "Paste a song, album or playlist link."}
        guard let link else{return "Use an open.spotify.com or music.apple.com link."}
        if link.spotifyTrack != nil{return "This starts the track in Spotify on this Mac."}
        return "Open the selection in \(link.source.rawValue) and press Play there."
    }
    var body:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text("Link music").font(.custom("HelveticaNeue-Medium",size:27)).tracking(-1.2)
                Spacer()
                Button("Cancel"){p.linkText="";p.linkPanel=false}.keyboardShortcut(.cancelAction)
            }
            if p.mirrorRequest?.source != .output {
            Toggle("React to audio when connected",isOn:$p.linkAudio).toggleStyle(.checkbox)
                .help("Measure the selected player on this Mac. Turn off to follow the playhead only.")
            }
            if let request=p.mirrorRequest {
                Text("Follow "+request.source.rawValue).font(.custom("Baskerville-Italic",size:28))
                Text("Match this code with the AbViz Flow tab on this Mac.").font(.callout)
                Text(request.code).font(.system(size:27,weight:.medium,design:.monospaced)).tracking(5)
                Text(request.source == .output ? "Every app’s sound can move the lines, including calls and notifications. The paired tab receives the Now Playing title, artist, timing and measured levels. No audio is sent.":"The tab receives track details and timing. When listening, it also receives sound levels and stroke positions. No audio is sent.").fixedSize(horizontal:false,vertical:true)
                if let selection=request.selection {
                    Text(selection.url.absoluteString).font(.caption).lineLimit(3)
                    Text(selection.spotifyTrack != nil ? "Confirming will start this track in Spotify.":"Confirming opens this selection. Press Play in the music app.").font(.callout)
                }
                Button{p.acceptMirror(withAudio:p.linkAudio)}label:{
                    Label(request.source == .output ? "Connect this tab to all Mac audio":request.selection == nil ? (p.linkAudio ? "Connect this tab with audio reaction":"Connect this tab · Clock only"):"Open selection and connect",systemImage:"link").frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
            Text("Follow what’s playing").font(.headline)
            HStack(spacing:12){
                ForEach(MusicSource.players){service in
                    Button {p.attach(service,withAudio:p.linkAudio)}label:{
                        HStack(spacing:8){
                            Image(systemName:service == .spotify ? "waveform.circle.fill":"music.note").foregroundStyle(service == .spotify ? Color(red:0.04,green:0.52,blue:0.29):Color(red:0.89,green:0.12,blue:0.27))
                                .font(.title2)
                            VStack(alignment:.leading,spacing:3){
                                Text(service.rawValue).fontWeight(.medium)
                                Text(p.linkAudio ? "Follow with audio":"Clock only").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"arrow.up.forward").font(.caption)
                        }.padding(13).background(Color.black.opacity(0.045),in:RoundedRectangle(cornerRadius:5))
                    }.buttonStyle(.plain).accessibilityLabel("Follow "+service.rawValue+(p.linkAudio ? " with audio":" clock only"))
                }
            }
            Button {p.attach(.output,withAudio:true)}label:{
                HStack(spacing:10){
                    Image(systemName:"waveform").font(.title2)
                    VStack(alignment:.leading,spacing:3){
                        Text("All Mac audio").fontWeight(.medium)
                        Text("All apps, including calls and alerts. Shows Now Playing titles.").font(.caption).opacity(0.86).fixedSize(horizontal:false,vertical:true)
                    }
                    Spacer()
                    Image(systemName:"arrow.right").font(.caption)
                }.padding(13).foregroundStyle(stock).background(Color(white:0.10),in:RoundedRectangle(cornerRadius:6))
            }.buttonStyle(.plain).accessibilityLabel("Listen to all Mac audio, including calls and notifications")
            Divider()
            Text("Open a link").font(.headline)
            HStack{
                TextField("Spotify or Apple Music URL",text:$p.linkText).textFieldStyle(.roundedBorder).focused($field).controlSize(.large)
                    .onSubmit{if link != nil{p.followLink(withAudio:p.linkAudio)}}
                Button(link?.spotifyTrack != nil ? "Play track":"Open"){p.followLink(withAudio:p.linkAudio)}.disabled(link==nil)
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }
            Text(instruction).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            Text("Allow System Audio Recording for sound. Player controls also need Automation. AbViz never uses the mic or saves live audio.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(26).frame(width:495).background(stock).preferredColorScheme(.light)
        .onAppear{field=p.mirrorRequest==nil}
    }
}
#endif
