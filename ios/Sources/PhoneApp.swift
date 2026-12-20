import SwiftUI
import UniformTypeIdentifiers
import UIKit

// The iPhone's AbViz Flow: the Mac's window (App.swift) laid out for a phone. The canvas,
// pens, transport and inspector are the Mac's own; the sheets say what an iPhone can do.

@main struct PhoneAbViz:App {
    @StateObject var p=Player()
    var body:some Scene {
        WindowGroup{ PhoneWorkspace(p:p) }
    }
}

private struct PhoneWorkspace:View{
    @ObservedObject var p:Player
    @Environment(\.scenePhase) private var phase
    @State private var imported:URL?
    var body:some View{
        GeometryReader{ geo in
            let wide=geo.size.width>geo.size.height
            Group {
                if p.full || wide {stage(full:true).ignoresSafeArea()}
                else {portrait}
            }
            .onChange(of:wide){_,now in if !now && p.full {p.full=false}}
        }
        .background(p.full ? Color.black:stock)
        .tint(tintColor).preferredColorScheme(.light)
        .statusBarHidden(p.full)
        .persistentSystemOverlays(p.full ? .hidden:.automatic)
        .onAppear{PhoneAudio.playback();p.start()}
        .onChange(of:p.playing){_,on in UIApplication.shared.isIdleTimerDisabled=on}
        .onOpenURL{ url in
            guard !p.sheet,!p.linkPanel,let link=WebHandoff.selection(url) else{return}
            p.linkText=link;p.linkPanel=true
        }
        .fileImporter(isPresented:$p.picking,allowedContentTypes:[.audio,.movie,.audiovisualContent]){ result in
            if case .success(let url)=result {open(url)}
        }
        .sheet(isPresented:$p.linkPanel,onDismiss:{p.mirrorRequest=nil}){PhoneLinkForm(p:p)}
        .sheet(isPresented:$p.sheet){PhoneExportForm(p:p).interactiveDismissDisabled(p.render != nil)}
        .alert("AbViz Flow",isPresented:Binding(get:{p.error != nil},set:{if !$0{p.error=nil}})){
            Button("OK",role:.cancel){p.error=nil}
        } message:{Text(p.error ?? "")}
    }

    /// The Files app hands over a link that is valid only while it's being read: keep a copy
    /// for playback, as the Mac reads the file in place.
    private func open(_ url:URL){
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent("Opened",isDirectory:true)
        try? fm.removeItem(at:dir)
        try? fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let copy=dir.appendingPathComponent(url.lastPathComponent)
        do {
            try fm.copyItem(at:url,to:copy)
            p.open(copy)
        } catch {p.error="Couldn’t read this file. "+error.localizedDescription}
    }

    private var portrait:some View{
        VStack(spacing:0){
            header
            hair.frame(height:1)
            titleRow
            stage(full:false).aspectRatio(16/9,contentMode:.fit)
            serviceRow
            options
            hair.frame(height:1)
            Transport(p:p).disabled(!p.ready)
            hair.frame(height:1)
            Inspector(p:p)
        }
    }

    private var header:some View{
        HStack(spacing:8){
            // The Mac's wordmark at its own size, scaled down to fit beside the buttons.
            Signature().fixedSize().scaleEffect(0.7,anchor:.leading).frame(width:166,height:40,alignment:.leading)
            Spacer(minLength:4)
            Button{p.linkPanel=true}label:{Label(p.service.map{short($0)} ?? "Link",systemImage:"link").lineLimit(1).fixedSize()}
                .buttonStyle(Action(bright:p.linked))
            Button{p.select()}label:{Image(systemName:"folder")}.buttonStyle(Action()).accessibilityLabel("Open media")
            if p.linked {
                Button{p.detach()}label:{Image(systemName:"xmark")}.buttonStyle(Action()).accessibilityLabel("Disconnect")
            } else {
                Button{p.exportPanel()}label:{Image(systemName:"square.and.arrow.up")}.buttonStyle(Action(bright:true))
                    .disabled(!p.canExport).accessibilityLabel("Export video")
            }
        }.padding(.horizontal,edge).frame(height:62).background(stock)
    }
    private func short(_ s:MusicSource)->String {s == .output ? "Mic":s.rawValue}

    private var titleRow:some View{
        HStack(spacing:10){
            VStack(alignment:.leading,spacing:3){
                Text(p.title).font(.custom("HelveticaNeue-Medium",size:25)).tracking(-1.1)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(p.look.artist.isEmpty ? (p.service?.rawValue ?? p.original?.pathExtension.uppercased() ?? "")+"   /   "+p.look.pen.title.uppercased() : p.look.artist)
                    .font(small).foregroundStyle(hint).lineLimit(1)
            }
            Spacer(minLength:5)
            if p.linked && p.ready {
                HStack(spacing:6){
                    Circle().fill(p.reactionStatus=="Audio live" ? Color(red:0.08,green:0.54,blue:0.29):hint)
                        .frame(width:7,height:7).scaleEffect(1+0.64*p.activity).frame(width:13,height:13)
                    Text(p.reactionStatus).font(small)
                }.fixedSize()
            }
        }.padding(.horizontal,edge).padding(.vertical,10).background(stock)
    }

    /// The Mac's option bar, as a row that scrolls sideways on a phone.
    private var options:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:10){
                glyph(p.look.clean ? "eye.slash":"eye","Hide or show all labels and guides",p.look.clean){p.look.clean.toggle()}
                if !p.look.video && !p.linked {
                    Menu {
                        Button("Landscape   16:9"){p.width="1920";p.height="1080"}
                        Button("Square   1:1"){p.width="1080";p.height="1080"}
                        Button("Portrait   4:5"){p.width="1080";p.height="1350"}
                        Button("Vertical   9:16"){p.width="1080";p.height="1920"}
                    }label:{Image(systemName:"aspectratio").foregroundStyle(tintColor).frame(width:26,height:28)}
                        .accessibilityLabel("Change preview and export size")
                }
                Picker("Playhead",selection:$p.look.tracking){
                    ForEach(Tracking.allCases.filter{!p.look.openEnded || $0 != .moving},id:\.self){ mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.labelsHidden().fixedSize()
                if !p.look.openEnded && !p.look.scroll && (!p.look.pinned || (p.look.timed && p.look.ruler && !p.look.clean)) {
                    Picker("Page length",selection:Binding(get:{p.look.pinned && (p.look.span == .full || p.look.span == .four) ? .glide:p.look.span},set:{p.look.span=$0})){
                        ForEach(Span.allCases.filter{v in p.look.pinned ? (v != .full && v != .four):(p.look.timed || v == .glide || v == .full)},id:\.self){v in
                            Text(p.look.pinned && v == .glide ? "4 bars":v.name).tag(v)
                        }
                    }.labelsHidden().fixedSize()
                }
                if p.look.video{glyph(p.look.high ? "rectangle.topthird.inset.filled":"rectangle.bottomthird.inset.filled","Move overlay to the other edge"){p.look.high.toggle()}}
                glyph("arrow.up.left.and.arrow.down.right","Full screen"){p.full=true}
            }.padding(.horizontal,edge)
        }.frame(height:48).background(stock)
    }

    /// The Mac's monitor stack: the canvas on its palette, and the same prompts over it.
    private func stage(full:Bool)->some View{
        ZStack{
            (p.look.video ? Color.black:Color(cgColor:p.look.palette.colors.0))
            Monitor(deck:p).aspectRatio(p.aspect,contentMode:.fit)
            if p.linked && p.data == nil {
                VStack(spacing:14){
                    Image(systemName:"link").font(.title).foregroundStyle(tintColor)
                    Text(p.serviceMessage.isEmpty ? "Connecting…":p.serviceMessage).font(.headline).multilineTextAlignment(.center).frame(maxWidth:320)
                    HStack{
                        if p.service != .output {Button("Open "+(p.service?.rawValue ?? "app")){p.remote.reveal()}}
                        Button("Reconnect"){p.retryService()}
                    }
                }.padding(18).background(stock,in:RoundedRectangle(cornerRadius:12))
            }else if p.loading || p.data==nil {
                stock.opacity(0.95)
                VStack(spacing:12){
                    if p.loading{ProgressView()}
                    Text(p.loading ? "Reading track…":"Open a song or a video").font(.headline)
                    if !p.loading {Button("Open media"){p.select()}.buttonStyle(Action(bright:true))}
                }
            }
            if full {
                VStack{
                    HStack{
                        Spacer()
                        Button{p.full=false}label:{
                            Image(systemName:"arrow.down.right.and.arrow.up.left").font(.system(size:15,weight:.semibold))
                                .foregroundStyle(tintColor).frame(width:38,height:38).background(stock.opacity(0.82),in:Circle())
                        }.accessibilityLabel("Leave full screen").opacity(p.playing ? 0.35:1)
                    }
                    Spacer()
                }.padding(14)
            }
        }.clipped()
    }

    @ViewBuilder private var serviceRow:some View{
        if let service=p.service,p.data != nil,(!p.serviceMessage.isEmpty || p.linkHint){
            HStack{
                Text(p.serviceMessage.isEmpty ? "To switch songs, press Play on the linked selection in "+service.rawValue+".":p.serviceMessage)
                    .foregroundStyle(tintColor).font(.footnote).lineLimit(2)
                Spacer(minLength:4)
                if service != .output {Button("Show player"){p.remote.reveal()}.font(.footnote)}
                if p.linkHint && p.serviceMessage.isEmpty{glyph("xmark","Dismiss"){p.linkHint=false}}
            }.padding(.horizontal,edge).padding(.vertical,5).background(stock)
        }
    }
}

/// The Mac's Link music sheet, for what an iPhone can follow.
private struct PhoneLinkForm:View {
    @ObservedObject var p:Player
    @FocusState private var field:Bool
    @State private var signedIn=SpotifyWeb.shared.signedIn
    private var link:TrackLink? {TrackLink(p.linkText)}
    private var instruction:String {
        if p.linkText.isEmpty{return "Paste a song, album or playlist link."}
        guard let link else{return "Use an open.spotify.com or music.apple.com link."}
        if link.spotifyTrack != nil{return "This starts the track in Spotify (Premium)."}
        return "Opens the selection in \(link.source.rawValue). Press Play there."
    }
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:14){
                HStack{
                    Text("Link music").font(.custom("HelveticaNeue-Medium",size:27)).tracking(-1.2)
                    Spacer()
                    Button("Cancel"){p.linkText="";p.linkPanel=false}
                }
                Toggle("React to audio when connected",isOn:$p.linkAudio).checkboxStyle()
                Text("Listens through the microphone to the music playing out loud. Turn off to follow the playhead only.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Text("Follow what’s playing").font(.headline)
                ForEach(MusicSource.players){service in
                    Button {p.attach(service,withAudio:p.linkAudio)}label:{
                        HStack(spacing:10){
                            Image(systemName:service == .spotify ? "waveform.circle.fill":"music.note").foregroundStyle(service == .spotify ? Color(red:0.04,green:0.52,blue:0.29):Color(red:0.89,green:0.12,blue:0.27))
                                .font(.title2).frame(width:30)
                            VStack(alignment:.leading,spacing:3){
                                Text(service.rawValue).fontWeight(.medium)
                                Text((p.linkAudio ? "Follow with audio":"Clock only")+(service == .spotify ? " · any device":" · the Music app")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"arrow.up.forward").font(.caption)
                        }.padding(13).background(Color.black.opacity(0.045),in:RoundedRectangle(cornerRadius:5))
                    }.buttonStyle(.plain).accessibilityLabel("Follow "+service.rawValue+(p.linkAudio ? " with audio":" clock only"))
                }
                Button {p.attach(.output,withAudio:true)}label:{
                    HStack(spacing:10){
                        Image(systemName:"mic.fill").font(.title2).frame(width:30)
                        VStack(alignment:.leading,spacing:3){
                            Text("Microphone").fontWeight(.medium)
                            Text("Any sound in the room, from any app or speaker.").font(.caption).opacity(0.86).fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer()
                        Image(systemName:"arrow.right").font(.caption)
                    }.padding(13).foregroundStyle(stock).background(Color(white:0.10),in:RoundedRectangle(cornerRadius:6))
                }.buttonStyle(.plain).accessibilityLabel("Listen through the microphone")
                Divider()
                Text("Open a link").font(.headline)
                HStack{
                    TextField("Spotify or Apple Music URL",text:$p.linkText).textFieldStyle(.roundedBorder).focused($field)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .onSubmit{if link != nil{p.followLink(withAudio:p.linkAudio)}}
                    Button(link?.spotifyTrack != nil ? "Play":"Open"){p.followLink(withAudio:p.linkAudio)}.disabled(link==nil)
                        .buttonStyle(.borderedProminent)
                }
                Text(instruction).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                Divider()
                Text("Spotify signs in once on its own page; its controls need Premium. The Music app asks for access to your library once. The microphone is used only while listening, and AbViz never saves live audio.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if signedIn {
                    Button("Sign out of Spotify"){
                        if p.service == .spotify {p.detach()}
                        SpotifyWeb.shared.signOut();signedIn=false
                    }.font(.callout)
                }
            }.padding(22)
        }.background(stock).tint(tintColor).preferredColorScheme(.light)
            .presentationDetents([.large])
    }
}

/// The Mac's Export sheet: native codecs, then the iPhone's share sheet (Save Video, AirDrop,
/// Files) for the result.
private struct PhoneExportForm:View{
    @ObservedObject var p:Player
    private let sizes=[("HD",1280,720),("Full HD",1920,1080),("4K",3840,2160),("Vertical",1080,1920),("Square",1080,1080),("Portrait",1080,1350)]
    var body:some View{
        NavigationStack{
            Form{
                if let value=p.render {
                    Section{
                        ProgressView(value:value)
                        HStack{
                            Text("\(Int(100*value))%").monospacedDigit()
                            Spacer()
                            Button("Cancel export",role:.destructive){p.cancel()}
                        }
                    }
                }else if let file=p.result{
                    Section{
                        Text(file.lastPathComponent).fontWeight(.medium).lineLimit(2)
                        ShareLink(item:file){Label("Save or share the video",systemImage:"square.and.arrow.up")}
                    } footer:{Text("Choose Save Video to keep it in Photos.")}
                }else{
                    Section{
                        HStack{
                            TextField("File name",text:$p.name)
                            Text("."+p.codec.ext).foregroundStyle(.secondary)
                        }
                        Picker("Format",selection:$p.codec){
                            ForEach(MovieFormat.allCases.filter{!$0.needsFFmpeg},id:\.self){f in Text(f.title).tag(f)}
                        }
                    }
                    Section("Frame size"){
                        HStack{
                            TextField("Width",text:$p.width).keyboardType(.numberPad)
                            Text("×").foregroundStyle(.secondary)
                            TextField("Height",text:$p.height).keyboardType(.numberPad)
                            Menu("Presets"){
                                ForEach(sizes.indices,id:\.self){i in
                                    let v=sizes[i]
                                    Button("\(v.0)   \(v.1) × \(v.2)"){p.width=String(v.1); p.height=String(v.2)}
                                }
                            }
                        }
                        HStack{
                            TextField("Frames per second",text:$p.rate).keyboardType(.decimalPad)
                            Text("fps").foregroundStyle(.secondary)
                            Menu("Rates"){
                                Button("Max · 240 fps"){p.rate="240"}
                                Divider()
                                ForEach(["23.976","24","25","29.97","30","48","50","59.94","60","90","120","144"],id:\.self){v in
                                    Button(v+" fps"){p.rate=v}
                                }
                            }
                        }
                    }
                    Section{
                        HStack{
                            TextField("Start",value:Binding(get:{p.a},set:{p.bounds($0,p.b)}),format:.number.precision(.fractionLength(3))).keyboardType(.decimalPad)
                            Text("to").foregroundStyle(.secondary)
                            TextField("End",value:Binding(get:{p.b},set:{p.bounds(p.a,$0)}),format:.number.precision(.fractionLength(3))).keyboardType(.decimalPad)
                            Button("Full track"){p.bounds(0,p.total)}
                        }
                    } header:{Text("Clip (sec)")} footer:{
                        Text(p.warning ?? ("Duration   "+clock(p.b-p.a,true)+"     •     "+(p.look.video ? "Original video + cursor":"Audio + cursor")))
                            .foregroundStyle(p.warning==nil ? Color.secondary:Color.orange)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(stock)
            .navigationTitle(p.result != nil ? "Video ready":p.render != nil ? "Rendering video":"Export video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{
                if p.render == nil {
                    ToolbarItem(placement:.cancellationAction){Button(p.result != nil ? "Done":"Cancel"){p.sheet=false}}
                }
                if p.render == nil && p.result == nil {
                    ToolbarItem(placement:.confirmationAction){Button("Export"){p.save(true)}.disabled(p.warning != nil)}
                }
            }
        }.tint(tintColor).preferredColorScheme(.light)
        .onAppear{if p.codec.needsFFmpeg {p.codec = .h264}}
    }
}
