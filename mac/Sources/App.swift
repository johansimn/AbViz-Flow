import SwiftUI
import UniformTypeIdentifiers

let stock=Color(cgColor:rgb(0xF6F4F0))
let tintColor=Color(cgColor:rgb(0x171716))
let panel=stock
let hair=Color.black.opacity(0.16)
let hint=Color(white:0.34)
let small=Font.custom("Menlo",size:12)
// The words and margins that differ between the Mac window and the iPhone.
#if os(macOS)
let edge:CGFloat=29
let doubleClick="Double-click"
let hereWaiting="Waiting for sound on this Mac"
let hereNoSignal="Play on this Mac. Allow System Audio Recording for AbViz Flow and retry after switching devices."
let hereListen="Measure only the selected player’s output on this Mac. No microphone or saved audio."
#else
let edge:CGFloat=16
let doubleClick="Double-tap"
let hereWaiting="Listening through the microphone"
let hereNoSignal="Play music out loud near this iPhone. Allow the microphone for AbViz Flow in Settings and retry."
let hereListen="Listen through this iPhone’s microphone. Nothing is recorded or saved."
#endif

struct Signature:View{
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:0){
            Canvas{ c,z in
                for j in 0..<8 {
                    let a=Double(j)/7
                    var curve=Path()
                    curve.move(to:CGPoint(x:1,y:18+4*a))
                    curve.addCurve(to:CGPoint(x:49,y:12-4*a),
                        control1:CGPoint(x:15,y:-27+39*a),control2:CGPoint(x:35,y:56-39*a))
                    c.stroke(curve,with:.color(tintColor),lineWidth:0.92)
                }
            }.frame(width:51,height:30).alignmentGuide(.firstTextBaseline){_ in 26}.padding(.trailing,10)
            Text("AbViz").font(.custom("HelveticaNeue-Bold",size:34)).tracking(-2.35)
            Text("Flow").font(.custom("Baskerville-Italic",size:38)).tracking(-2.4).padding(.leading,5)
        }.accessibilityElement(children:.ignore).accessibilityLabel("AbViz Flow")
    }
}

#if os(macOS)
private final class Lifecycle:NSObject,NSApplicationDelegate {
    weak var deck:Player?
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard let p=deck,p.render != nil else{return .terminateNow}
        p.quitting=true;p.cancel()
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
@main struct PlayheadApp:App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @StateObject var p=Player()
    var body:some Scene {
        Window("AbViz Flow",id:"deck"){ Workspace(p:p).onAppear{lifecycle.deck=p} }
            .defaultSize(width:1270,height:862)
            .windowResizability(.contentMinSize)
            .commands{
                CommandGroup(replacing:.newItem){
                    Button("Open Media…"){p.select()}.keyboardShortcut("o").disabled(p.sheet)
                    Button("Link Music…"){p.linkPanel=true}.keyboardShortcut("k",modifiers:[.command,.shift]).disabled(p.sheet || p.linkPanel)
                    Button("Open Demo"){p.demo()}.disabled(p.sheet || p.linkPanel)
                    Divider()
                    Button("Export Video…"){p.exportPanel()}.keyboardShortcut("e").disabled(!p.canExport || p.sheet)
                }
                CommandMenu("Playback"){
                    Group{
                        if p.service == .output {
                            Button("Disconnect Mac Audio"){p.detach()}
                        } else {
                        Button(p.playing ? "Pause":"Play"){p.toggle()}.keyboardShortcut(.space,modifiers:[])
                        Button(p.look.timed ? "Previous Beat":"Back 5 Seconds"){p.jump(-1)}.keyboardShortcut(.leftArrow,modifiers:[])
                        Button(p.look.timed ? "Next Beat":"Forward 5 Seconds"){p.jump(1)}.keyboardShortcut(.rightArrow,modifiers:[])
                        Button("Restart"){p.seek(p.a)}.keyboardShortcut("r")
                        Toggle("Loop",isOn:$p.loop).keyboardShortcut("l").disabled(p.linked)
                        }
                        Divider()
                        Button("Set Beat 1 Here"){p.align(p.now)}.keyboardShortcut("b")
                        if !p.linked {
                        Button("Mark In"){p.bounds(p.now,p.b)}.keyboardShortcut("i")
                        Button("Mark Out"){p.bounds(p.a,p.now)}.keyboardShortcut("u")
                        Button("Clear Trim"){p.bounds(0,p.total)}.keyboardShortcut("k")
                        }
                    }.disabled(!p.ready || p.sheet || p.linkPanel)
                }
            }
    }
}
#endif

/// The Mac's two button looks; the iPhone shares them.
struct Action:ButtonStyle{
    var bright=false
    func makeBody(configuration:Configuration)->some View{
        configuration.label.font(.system(size:13,weight:.semibold))
            .padding(.horizontal,15).frame(height:34)
            .foregroundStyle(bright ? Color.white:tintColor)
            .background(bright ? tintColor:Color.clear,in:Capsule())
            .overlay{Capsule().stroke(bright ? Color.clear:hair,lineWidth:1)}
            .opacity(configuration.isPressed ? 0.6:1)
    }
}
func glyph(_ symbol:String,_ help:String,_ selected:Bool=false,_ perform:@escaping ()->Void)->some View{
    Button(action:perform){
        Image(systemName:symbol).font(.system(size:14,weight:.medium))
            .foregroundStyle(selected ? Color(cgColor:rgb(0x3338B3)):tintColor)
            .frame(width:26,height:28).contentShape(Rectangle())
    }.buttonStyle(.plain).help(help).accessibilityLabel(help)
}
#if os(macOS)
private struct Workspace:View{
    @ObservedObject var p:Player
    var body:some View{
        VStack(spacing:0){
            if !p.full {
                HStack(spacing:12){
                    Signature()
                    Spacer()
                    if !p.browserState.isEmpty{
                        Button{p.stopMirror()}label:{Label(p.browserState,systemImage:"display")}.font(small).buttonStyle(.plain)
                        .help("Disconnect the browser only").lineLimit(1)
                    }
                    Button{p.linkPanel=true}label:{Label(p.service?.rawValue ?? "Link music",systemImage:"link")}.buttonStyle(Action(bright:p.linked)).help("Follow one player or listen to all Mac audio")
                    Button{p.select()}label:{Label("Open media",systemImage:"folder")}.buttonStyle(Action())
                    if p.linked {
                        Button{p.detach()}label:{Label("Disconnect",systemImage:"xmark")}.buttonStyle(Action())
                    }else {
                        Button{p.exportPanel()}label:{Label("Export",systemImage:"square.and.arrow.up")}.buttonStyle(Action(bright:true)).disabled(!p.canExport)
                    }
                }.padding(.horizontal,28).frame(height:78).background(panel)
                hair.frame(height:1)
            }
            HStack(spacing:0){
                VStack(spacing:0) {
                    if !p.full {options}
                    ZStack{
                        (p.look.video ? Color.black:Color(cgColor:p.look.palette.colors.0))
                        Monitor(deck:p).aspectRatio(p.aspect,contentMode:.fit)
                        if p.linked && p.data == nil && !p.over {
                            VStack(spacing:18){
                                Image(systemName:"link").font(.largeTitle).foregroundStyle(tintColor)
                                Text(p.serviceMessage).font(.headline).multilineTextAlignment(.center).frame(maxWidth:420)
                                HStack{
                                    Button("Open "+(p.service?.rawValue ?? "app")){p.remote.reveal()}
                                    Button("Reconnect"){p.retryService()}
                                }
                            }.padding(22).background(stock,in:RoundedRectangle(cornerRadius:12))
                        }else if p.loading || p.over || p.data==nil {
                            panel.opacity(0.95)
                            VStack(spacing:15){
                                if p.loading{ProgressView()}
                                Text(p.over ? "Drop media or music link":p.loading ? "Reading track…":"Drop audio or video here")
                                    .font(.headline)
                            }
                        }
                    }.clipped()
                    if let service=p.service,p.data != nil,(!p.serviceMessage.isEmpty || p.linkHint){
                        HStack{
                            Text(p.serviceMessage.isEmpty ? "To switch songs, press Play on the linked selection in "+service.rawValue+".":p.serviceMessage).foregroundStyle(tintColor).font(.callout)
                            Button("Show player"){p.remote.reveal()}
                            if p.linkHint && p.serviceMessage.isEmpty{glyph("xmark","Dismiss"){p.linkHint=false}}
                        }.padding(.vertical,5)
                    }
                    if !p.full{Transport(p:p).disabled(!p.ready)}
                }
                if !p.full{
                    hair.frame(width:1)
                    Inspector(p:p).frame(width:326).background(panel)
                }
            }
        }
        .frame(minWidth:980,minHeight:670)
        .background(stock)
        .tint(tintColor).preferredColorScheme(.light)
        .onOpenURL { url in
            guard !p.sheet,!p.linkPanel else{return}
            if let request=MirrorRequest(url){
                p.mirrorRequest=request;p.linkText=request.selection?.url.absoluteString ?? "";p.linkPanel=true;return
            }
            guard let link=WebHandoff.selection(url) else{return}
            p.linkText=link;p.linkPanel=true
        }
        .onAppear{p.start()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in p.close()}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willEnterFullScreenNotification)){_ in p.full=true}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willExitFullScreenNotification)){_ in p.full=false}
        .sheet(isPresented:$p.linkPanel,onDismiss:{p.mirrorRequest=nil}){LinkForm(p:p)}
        .sheet(isPresented:$p.sheet){ExportForm(p:p).interactiveDismissDisabled(p.render != nil)}
        .onChange(of:p.error){_,msg in
            guard let msg=msg else{return}
            DispatchQueue.main.async{
                let alert=NSAlert();alert.messageText="AbViz Flow";alert.informativeText=msg
                if let w=NSApp.keyWindow ?? NSApp.mainWindow{alert.beginSheetModal(for:w)}
                p.error=nil
            }
        }
        .onDrop(of:[UTType.fileURL,.url,.plainText],isTargeted:$p.over){items in
            guard let item=items.first,!p.sheet,!p.linkPanel else{return false}
            if item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                item.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier){d,_ in
                    if let d,let url=URL(dataRepresentation:d,relativeTo:nil),url.isFileURL{DispatchQueue.main.async{p.open(url)}}
                }
            }else if item.canLoadObject(ofClass:URL.self){
                _=item.loadObject(ofClass:URL.self){url,_ in
                    guard let url else{return}
                    DispatchQueue.main.async{p.linkText=url.absoluteString;p.linkPanel=true}
                }
            }else{
                _=item.loadObject(ofClass:String.self){s,_ in
                    guard let s else{return}
                    DispatchQueue.main.async{p.linkText=String(s.prefix(4096));p.linkPanel=true}
                }
            }
            return true
        }
    }
    var options:some View{
        HStack(spacing:10){
            VStack(alignment:.leading,spacing:4){
                Text(p.title).font(.custom("HelveticaNeue-Medium",size:32)).tracking(-1.4)
                    .lineLimit(2).minimumScaleFactor(0.72).truncationMode(.tail).help(p.title)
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
            glyph(p.look.clean ? "eye.slash":"eye","Hide or show all labels and guides",p.look.clean){p.look.clean.toggle()}
            if !p.look.video && !p.linked {
                Menu {
                    Button("Landscape   16:9"){p.width="1920";p.height="1080"}
                    Button("Square   1:1"){p.width="1080";p.height="1080"}
                    Button("Portrait   4:5"){p.width="1080";p.height="1350"}
                    Button("Vertical   9:16"){p.width="1080";p.height="1920"}
                }label:{Image(systemName:"aspectratio")}
                    .borderlessMenu().fixedSize().help("Change preview and export size")
            }
            Picker("Playhead",selection:$p.look.tracking){
                ForEach(Tracking.allCases.filter{!p.look.openEnded || $0 != .moving},id:\.self){ mode in
                    Text(mode.rawValue).tag(mode)
                }
            }.labelsHidden().frame(width:120)
                .help("Scroll left keeps the cursor fixed and carries each hit to the left with playback.")
            if !p.look.openEnded && !p.look.scroll && (!p.look.pinned || (p.look.timed && p.look.ruler && !p.look.clean)) {
                Picker("Page length",selection:Binding(get:{p.look.pinned && (p.look.span == .full || p.look.span == .four) ? .glide:p.look.span},set:{p.look.span=$0})){
                    ForEach(Span.allCases.filter{v in p.look.pinned ? (v != .full && v != .four):(p.look.timed || v == .glide || v == .full)},id:\.self){v in
                        Text(p.look.pinned && v == .glide ? "4 bars":v.name).tag(v)
                    }
                }.labelsHidden().frame(width:109)
            }
            if p.look.video{glyph(p.look.high ? "rectangle.topthird.inset.filled":"rectangle.bottomthird.inset.filled","Move overlay to the other edge"){p.look.high.toggle()}}
            glyph("arrow.up.left.and.arrow.down.right","Full screen"){NSApp.mainWindow?.toggleFullScreen(nil)}
        }.padding(.horizontal,28).frame(height:83)
    }
}
#endif

// Shared with the iPhone (ios/Sources/PhoneApp.swift).
struct Transport:View{
    @ObservedObject var p:Player
    var body:some View{
        if p.service == .output {
            HStack(spacing:14){
                Image(systemName:"waveform").font(.title2)
                VStack(alignment:.leading,spacing:4){
                    Text("Live session").font(.headline)
                    Text(clock(p.elapsed,true)).font(.system(size:12,design:.monospaced)).foregroundStyle(hint)
                }
                Spacer()
                if !p.meterNote.isEmpty {
                    Text(p.meterNote).font(.caption).foregroundStyle(hint).fixedSize(horizontal:false,vertical:true)
                    Button("Retry audio"){p.react()}.buttonStyle(Action())
                }else if p.inputLabel=="No signal" {
                    Text(hereWaiting).font(.callout).foregroundStyle(hint)
                    Button("Retry audio"){p.retryAudio()}.buttonStyle(Action())
                }else{
                    Text("Playback stays in your apps").font(.callout).foregroundStyle(hint)
                }
                Spacer()
                Button(p.metering ? "Stop listening":"Disconnect"){p.detach()}.buttonStyle(Action(bright:true))
            }.padding(.horizontal,edge).frame(height:105).background(panel)
        } else {
        VStack(spacing:12){
            HStack(spacing:15){
                Text(clock(p.elapsed,true)).foregroundStyle(tintColor)
                if p.look.openEnded {
                    Spacer()
                    Text("Following playback").foregroundStyle(hint)
                    Spacer()
                } else {
                GeometryReader{geo in
                    let width=geo.size.width
                    let unit=width/max(0.00001,p.total)
                    ZStack(alignment:.leading){
                        Rectangle().fill(hair).frame(height:1)
                        Rectangle().fill(.black.opacity(0.19)).frame(width:max(0,(p.b-p.a)*unit),height:1.5).offset(x:p.a*unit)
                        Rectangle().fill(tintColor).frame(width:max(0,(p.elapsed-p.a)*unit),height:1.5).offset(x:p.a*unit)
                        Rectangle().fill(tintColor).frame(width:2,height:20).offset(x:p.elapsed*unit-1)
                    }.frame(width:width,height:22,alignment:.leading).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged{p.scrub($0.location.x/unit)}.onEnded{_ in p.stopScrub()})
                        .accessibilityElement().accessibilityLabel("Track position").accessibilityValue(clock(p.elapsed,true))
                        .accessibilityAdjustableAction{p.jump($0 == .increment ? 1:-1)}
                }.frame(height:22)
                Text(clock(p.total,true)).foregroundStyle(hint)
                }
            }.font(.system(size:12,weight:.medium,design:.monospaced))
            TransportRows{
                HStack(spacing:9){
                    if p.linked{glyph("backward.end.fill","Previous track"){p.remote.skip(-1)}}else{glyph("backward.end.fill","Restart clip"){p.seek(p.a)}}
                    glyph(p.look.timed ? "backward.frame.fill":"gobackward.5",p.look.timed ? "Previous beat":"Back 5 seconds"){p.jump(-1)}
                    Button{p.toggle()}label:{
                        Image(systemName:p.playing ? "pause.fill":"play.fill").font(.system(size:18,weight:.semibold))
                            .foregroundStyle(stock).frame(width:51,height:51).background(tintColor,in:Circle())
                    }.buttonStyle(.plain).accessibilityLabel(p.playing ? "Pause":"Play").help("Play or pause (Space)")
                    glyph(p.look.timed ? "forward.frame.fill":"goforward.5",p.look.timed ? "Next beat":"Forward 5 seconds"){p.jump(1)}
                    if p.linked{glyph("forward.end.fill","Next track"){p.remote.skip(1)}}else{glyph("repeat","Loop clip",p.loop){p.loop.toggle()}}
                }
                HStack(spacing:6){
                    Button{p.tab="Timing"}label:{
                        HStack(spacing:6){
                            Image(systemName:"metronome")
                            Text(p.look.timed ? String(format:"%g BPM",p.look.grid.bpm):"Tap BPM")
                        }.font(small).foregroundStyle(p.look.grid.confidence<0.25 && !p.manual ? Color.orange:hint)
                            .padding(.horizontal,10).frame(height:30).overlay{Capsule().stroke(hair,lineWidth:1)}
                    }.buttonStyle(.plain).help("Set tempo and first beat")
                    if p.linked {
                        Spacer()
                        Button("Show player"){p.remote.reveal()}.buttonStyle(.plain).foregroundStyle(tintColor)
                    } else {
                    Menu{
                        Button("Set start here"){p.bounds(p.now,p.b)}
                        Button("Set end here"){p.bounds(p.a,p.now)}
                        Button("Clear trim"){p.bounds(0,p.total)}
                    } label:{Image(systemName:"scissors").foregroundStyle(p.a>0 || p.b<p.total ? tintColor:hint)}
                        .borderlessMenu().fixedSize().help("Trim clip")
                    Spacer()
                    glyph(p.volume>0 ? "speaker.wave.2.fill":"speaker.slash.fill","Mute or unmute"){p.mute()}
                    #if os(macOS)
                    Slider(value:Binding(get:{p.volume},set:p.gain),in:0...1).frame(width:88).accessibilityLabel("Preview volume")
                    #endif
                    }
                }
            }
        }.padding(.horizontal,edge).padding(.vertical,19).background(panel)
        }
    }
}
struct Inspector:View{
    @ObservedObject var p:Player
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:0){
                ForEach(["Cursors","Timing"],id:\.self){key in
                    Button{p.tab=key}label:{
                        Text(key=="Cursors" ? "Lines":key)
                            .font(.custom("HelveticaNeue-Medium",size:15))
                            .foregroundStyle(p.tab==key ? tintColor:hint)
                            .frame(maxWidth:.infinity).frame(height:49)
                            .contentShape(Rectangle())
                            .overlay(alignment:.bottom){Rectangle().fill(p.tab==key ? tintColor:hair).frame(height:p.tab==key ? 1.8:0.7)}
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,21).padding(.bottom,7)
            ScrollView{
                VStack(alignment:.leading,spacing:16){
                    if p.tab=="Cursors"{gallery}else{timing}
                }.padding(.horizontal,19).padding(.bottom,20).padding(.top,5)
            }
        }
    }
    var gallery:some View{
        Group{
            HStack{
                Menu{
                    ForEach(Pen.groups.indices,id:\.self){i in Button(Pen.groups[i]){p.cursorGroup=i}}
                } label:{
                    Text(Pen.groups[p.cursorGroup]).font(.custom("Baskerville-Italic",size:30)).tracking(-1.25)
                }.borderlessMenu().menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Collection")
                Spacer()
                Text("\(p.cursorGroup+1) / \(Pen.groups.count)").font(small).foregroundStyle(hint)
                glyph("chevron.left","Previous collection"){p.cursorGroup=(p.cursorGroup+Pen.groups.count-1)%Pen.groups.count}
                glyph("chevron.right","Next collection"){p.cursorGroup=(p.cursorGroup+1)%Pen.groups.count}
            }
            if p.linked{audioControl}
            HStack {
            Toggle("Beat lock",isOn:$p.look.beatLock).checkboxStyle()
                .help("One stroke per detected hit. Turn off for continuous flow.").disabled(p.look.response==0)
            Spacer()
            }
            HStack(spacing:8){
                Text("Preview FPS").font(.system(size:13,weight:.medium))
                Spacer(minLength:2)
                if p.playing && p.previewFPS>0 {
                    Text("\(p.previewFPS) fps").font(small).monospacedDigit().foregroundStyle(hint)
                        .help(p.displayDetail)
                }
                Picker("Preview frame rate",selection:$p.previewRate) {
                    ForEach(PreviewRate.allCases,id:\.self){rate in Text(rate.label).tag(rate)}
                }.labelsHidden().frame(width:99)
                    .help("Max follows the fastest refresh rate of the current display. Export has a separate frame rate.")
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:9){
                ForEach(Pen.sets[p.cursorGroup]){pen in
                    let selected=pen==p.look.pen
                    Button{p.look.pen=pen}label:{
                        VStack(spacing:0){
                            Miniature(pen:pen,ink:pen==p.look.pen ? rgb(0x141411):rgb(0x605F5C),playing:p.playing).frame(height:55)
                            Text(pen.title).font(.system(size:13,weight:selected ? .semibold:.regular)).foregroundStyle(tintColor).padding(.bottom,8)
                        }.frame(maxWidth:.infinity)
                            .background(selected ? Color.white.opacity(0.5):Color.clear,in:RoundedRectangle(cornerRadius:6))
                            .overlay{RoundedRectangle(cornerRadius:6).stroke(selected ? tintColor:hair,lineWidth:selected ? 1.5:0.7)}
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(pen.title)
                }
            }
            Divider()
            if !p.look.video {
            VStack(spacing:10){
                HStack{Text("Palette").fontWeight(.medium);Spacer();Text(p.look.palette.name).font(small).foregroundStyle(hint)}
                HStack(spacing:8){
                    ForEach(Palette.allCases){v in
                        Button{p.look.palette=v}label:{
                            Circle().fill(Color(cgColor:v.colors.0)).frame(height:24)
                                .overlay{Circle().fill(Color(cgColor:v.colors.2)).frame(width:9)}
                                .overlay{Circle().stroke(hair,lineWidth:0.6)}.padding(3).overlay{Circle().stroke(p.look.palette==v ? tintColor:Color.clear,lineWidth:1.2)}
                        }.buttonStyle(.plain).help(v.name).accessibilityLabel(v.name)
                    }
                }
            }
            }
            VStack(spacing:8){
                setting("React",$p.look.response,0...1.75).help("Shape and pace follow the sound. Set to zero for steady motion.")
                setting("Width",$p.look.weight,0.65...2.2)
                setting("Trail",$p.look.tail,0...1.7)
                setting("Motion",Binding(get:{p.look.motion},set:{value in let t=p.pictureTime;p.look.setMotion(value,at:t)}),0.25...2).help(p.look.scrollRate>0 ? "Set the speed of the scrolling ink and beat ruler together.":"Scale the drawing speed without moving the playhead off time.")
                setting("Bleed",$p.look.bleed,0...1.7)
            }
            Divider()
            VStack(alignment:.leading,spacing:10){
                if p.look.pen == .wash && p.look.pinned && !p.look.video {Toggle("Wide wash",isOn:$p.look.wide)}
                Toggle("Lines only",isOn:$p.look.clean)
                if !p.look.clean {
                if !p.look.video {
                    Toggle("Track title",isOn:$p.look.titles)
                    if !p.look.openEnded {Toggle("Progress line",isOn:$p.look.progress)}
                }
                Toggle(p.look.timed ? "Bar ruler":"Time ruler",isOn:$p.look.ruler)
                Toggle("Timecode",isOn:$p.look.timeLabel)
                }
                if p.look.video{Toggle("Place at top",isOn:$p.look.high)}
            }.checkboxStyle()
        }
    }
    func setting(_ label:String,_ binding:Binding<Double>,_ range:ClosedRange<Double>)->some View{
        HStack{
            Text(label).frame(width:50,alignment:.leading)
            Slider(value:binding,in:range).controlSize(.small).accessibilityLabel(label)
            Text(String(format:"%.2f×",binding.wrappedValue)).font(small).foregroundStyle(hint).frame(width:44,alignment:.trailing)
        }
    }
    private var audioControl:some View{
        VStack(alignment:.leading,spacing:7){
            HStack{
                Button{p.react()}label:{
                    Label(p.pendingAudio ? "Cancel listening":(p.metering ? "Stop listening":"React to audio"),systemImage:"waveform").font(.system(size:13,weight:.medium))
                        .padding(.horizontal,12).frame(height:32)
                        .foregroundStyle(p.metering ? tintColor:Color.white)
                        .background(p.metering ? Color.black.opacity(0.065):tintColor,in:Capsule())
                }.buttonStyle(.plain)
                .help(p.service == .output ? "Stop measuring all Mac audio.":hereListen)
                Spacer()
                HStack(spacing:5){
                    if p.metering && p.inputLabel=="Audio live" {
                        ZStack(alignment:.leading){
                            Capsule().fill(hair)
                            Capsule().fill(Color(red:0.08,green:0.54,blue:0.29)).frame(width:3+66*p.activity)
                        }.frame(width:69,height:4).accessibilityLabel("Live audio level")
                            .accessibilityValue(String(Int(100*p.activity))+" percent")
                    }else{Text(p.inputLabel).font(small)}
                }
            }
            if p.metering && p.look.response==0 {
                Button("Turn line reaction back on"){p.look.response=1}
            }else if !p.meterNote.isEmpty {
                Text(p.meterNote).font(.caption).foregroundStyle(hint).fixedSize(horizontal:false,vertical:true)
            }else if p.metering && p.inputLabel=="No signal" {
                Text(hereNoSignal).font(.caption).foregroundStyle(hint).fixedSize(horizontal:false,vertical:true)
                Button("Retry audio"){p.retryAudio()}
            }else if !p.metering && !p.pendingAudio && !p.manual {
                Text("Only the playhead is linked. Turn on React to audio to follow the beat.").font(.caption).foregroundStyle(hint).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var timing:some View{
        Group{
            HStack{
                Text("Beat grid").font(.headline)
                Spacer()
                Button("Reset"){p.resetTiming()}.disabled(!p.manual)
            }
            Text(p.manual ? "Manual timing":p.service == .output ? "The line follows live sound. Tap along to add a beat ruler.":p.linked ? (p.look.timed ? "Tempo from Apple Music. Set beat 1 on a downbeat for alignment.":"Following the player clock. To mark the beat, tap along starting on a downbeat."):p.look.grid.confidence<0.25 ? "Tempo is uncertain. Tap along, then set beat 1 on a downbeat.":"Estimated from this track. Tap along to adjust the tempo.")
                .font(.callout).foregroundStyle(hint).fixedSize(horizontal:false,vertical:true)
            HStack{
                TextField("BPM",value:Binding(get:{p.look.grid.bpm},set:p.tempo),format:.number.precision(.fractionLength(0...2)))
                    .font(.system(size:22,weight:.semibold,design:.monospaced)).frame(width:91)
                Text("BPM").font(small).foregroundStyle(hint)
                Spacer()
                Button("½"){p.tempo(p.look.grid.bpm/2)}
                Button("2×"){p.tempo(p.look.grid.bpm*2)}
            }
            Button{p.tap()}label:{Label("Tap tempo",systemImage:"hand.tap").frame(maxWidth:.infinity)}.buttonStyle(Action())
            Picker("Beats per bar",selection:$p.look.meter){ForEach(2...7,id:\.self){v in Text("\(v) / 4").tag(v)}}
            Divider()
            Text("First downbeat").font(.headline)
            HStack{
                Button("−10 ms"){p.align(p.look.grid.origin-0.01)}
                Spacer()
                Text(String(format:"%.3f s",p.look.grid.origin)).font(.system(size:12,design:.monospaced))
                Spacer()
                Button("+10 ms"){p.align(p.look.grid.origin+0.01)}
            }
            Button{p.align(p.now)}label:{Label("Set beat 1 here",systemImage:"scope").frame(maxWidth:.infinity)}.buttonStyle(Action(bright:true))
            Divider()
            if !p.look.video && !p.linked{
                Text("Display title").font(.headline)
                TextField("Leave blank to hide",text:$p.look.title)
            }
            Group {
                let shift=p.linked ? $p.visualOffset:$p.look.fileOffset
                HStack{
                    Text("Visual offset").font(.headline)
                    Spacer()
                    Button("Zero"){shift.wrappedValue=0}.disabled(shift.wrappedValue==0)
                }
                HStack{
                    Slider(value:shift,in:-500...500,step:5).accessibilityLabel("Visual offset in milliseconds")
                    Text(String(format:"%+.0f ms",shift.wrappedValue)).font(small).frame(width:66)
                }
                Text("Move left to delay the ink for wireless headphones. File exports include this adjustment.").foregroundStyle(hint).font(.callout).fixedSize(horizontal:false,vertical:true)
                Divider()
            }
            Text(p.service == .output ? "Use the source app to control playback. "+doubleClick+" the lines for full screen.":"Drag across the lane to scrub. The arrows move by "+(p.look.timed ? "one beat.":"five seconds.")+" "+doubleClick+" for full screen.")
                .foregroundStyle(hint).font(.callout).fixedSize(horizontal:false,vertical:true)
        }
    }
}

/// The transport's buttons and its tempo / trim / mute row: one row over the other on the Mac,
/// stacked on a phone, which is too narrow for both.
struct TransportRows<Content:View>:View {
    @ViewBuilder var content:Content
    var body:some View {
        #if os(macOS)
        ZStack{content}
        #else
        VStack(spacing:12){content}
        #endif
    }
}

extension View {
    /// The Mac's checkbox; iPhone uses its own switch.
    @ViewBuilder func checkboxStyle()->some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        toggleStyle(.switch).tint(Color(cgColor:rgb(0x3338B3)))
        #endif
    }
    /// A menu drawn as its label alone.
    @ViewBuilder func borderlessMenu()->some View {
        #if os(macOS)
        menuStyle(.borderlessButton)
        #else
        menuStyle(.button).buttonStyle(.plain)
        #endif
    }
}
