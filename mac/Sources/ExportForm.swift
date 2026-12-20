#if os(macOS)
// The Mac's sheet. The iPhone's is in ios/Sources/PhoneApp.swift.
import SwiftUI

struct ExportForm:View{
    @ObservedObject var p:Player
    private let sizes=[("HD",1280,720),("Full HD",1920,1080),("4K",3840,2160),("Vertical",1080,1920),("Square",1080,1080),("Portrait",1080,1350)]
    var body:some View{
        VStack(alignment:.leading,spacing:18){
            HStack{
                Text(p.result != nil ? "Video ready":p.render != nil ? "Rendering video":"Export video").font(.custom("HelveticaNeue-Medium",size:27)).tracking(-1.2)
                Spacer()
                Text(p.look.pen.title).font(.callout).foregroundStyle(.secondary)
            }
            if let value=p.render {
                ProgressView(value:value)
                HStack{
                    Text("\(Int(100*value))%").monospacedDigit()
                    Spacer()
                    Button("Cancel export"){p.cancel()}
                }
            }else if let file=p.result{
                Text(file.lastPathComponent).fontWeight(.medium).lineLimit(2)
                Text(p.temporary ? "This copy is temporary. Share it now or move it to a permanent folder.":file.deletingLastPathComponent().path)
                    .foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                HStack{
                    Button("Show in Finder"){NSWorkspace.shared.activateFileViewerSelecting([file])}
                    ShareLink(item:file){Label("Share",systemImage:"square.and.arrow.up")}
                    Spacer()
                    Button("Done"){p.sheet=false}.keyboardShortcut(.defaultAction)
                }
            }else{
                Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:15){
                    GridRow{
                        Text("Name")
                        HStack{
                            TextField("File name",text:$p.name)
                            Text("."+p.codec.ext).foregroundStyle(.secondary)
                        }
                    }
                    GridRow{
                        Text("Folder")
                        HStack{
                            TextField("Output folder",text:$p.folder)
                            Button("Browse…"){p.browse()}
                        }
                    }
                    Divider()
                    GridRow{
                        Text("Format")
                        Picker("Format",selection:$p.codec){
                            ForEach(MovieFormat.allCases,id:\.self){f in
                                Text(f.title+(f.needsFFmpeg ? "  (FFmpeg)":"")).tag(f)
                            }
                        }.labelsHidden()
                    }
                    GridRow{
                        Text("Frame size")
                        HStack{
                            TextField("Width",text:$p.width).frame(width:74)
                            Text("×")
                            TextField("Height",text:$p.height).frame(width:74)
                            Spacer()
                            Menu("Presets"){
                                ForEach(sizes.indices,id:\.self){i in
                                    let v=sizes[i]
                                    Button("\(v.0)   \(v.1) × \(v.2)"){p.width=String(v.1); p.height=String(v.2)}
                                }
                            }.frame(width:106)
                        }
                    }
                    GridRow{
                        Text("Frame rate")
                        HStack{
                            TextField("Frames per second",text:$p.rate).frame(width:120)
                            Text("fps").foregroundStyle(.secondary)
                            Spacer()
                            Menu("Rates"){
                                Button("Max · 240 fps"){p.rate="240"}
                                Divider()
                                ForEach(["23.976","24","25","29.97","30","48","50","59.94","60","90","120","144"],id:\.self){v in
                                    Button(v+" fps"){p.rate=v}
                                }
                            }.frame(width:106)
                        }
                    }
                    Divider()
                    GridRow{
                        Text("Clip (sec)")
                        HStack{
                            TextField("Start",value:Binding(get:{p.a},set:{p.bounds($0,p.b)}),format:.number.precision(.fractionLength(3))).frame(width:90)
                            Text("to").foregroundStyle(.secondary)
                            TextField("End",value:Binding(get:{p.b},set:{p.bounds(p.a,$0)}),format:.number.precision(.fractionLength(3))).frame(width:90)
                            Spacer()
                            Button("Full track"){p.bounds(0,p.total)}
                        }
                    }
                }
                Text(p.warning ?? ("Duration   "+clock(p.b-p.a,true)+"     •     "+(p.look.video ? "Original video + cursor":"Audio + cursor")))
                    .foregroundStyle(p.warning==nil ? Color.secondary:Color.orange).font(.callout)
                    .fixedSize(horizontal:false,vertical:true)
                HStack{
                    Button("Cancel"){p.sheet=false}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Quick Share"){p.save(true)}.disabled(p.warning != nil).help("Render a temporary copy and open sharing options")
                    Button("Save video"){p.save(false)}.keyboardShortcut(.defaultAction).disabled(p.warning != nil)
                }
            }
        }.padding(26).frame(width:502).background(stock).preferredColorScheme(.light)
    }
}
#endif
