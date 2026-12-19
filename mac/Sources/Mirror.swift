import Foundation
import Network

/// One short-lived, read-only connection to a tab on this same Mac.
/// This endpoint has no transport, media, file or arbitrary URL commands.
final class Mirror {
    static let port:UInt16 = 52741
    static let host = "127.0.0.1:\(port)"
    #if ABVIZ_PREVIEW
    static let origin = "http://127.0.0.1:52818"
    #else
    static let origin = "https://abviz-flow.genialcow15.chatgpt.site"
    #endif
    private let session:String
    private let snapshot:()->MirrorSnapshot?
    private let status:(String)->Void
    private var listener:NWListener?
    private var clients=[ObjectIdentifier:NWConnection]()
    private var lastContact=0.0
    private var timer:Timer?
    private var paired=false
    private var active=false
    init(_ session:String,snapshot:@escaping ()->MirrorSnapshot?,status:@escaping (String)->Void){
        self.session=session;self.snapshot=snapshot;self.status=status
    }
    func start(){
        guard !active else{return}
        active=true;lastContact=ProcessInfo.processInfo.systemUptime
        do{
            let params=NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:NWEndpoint.Port(rawValue:Self.port)!)
            params.requiredInterfaceType = .loopback
            params.allowLocalEndpointReuse=true
            let server=try NWListener(using:params)
            server.newConnectionHandler={ [weak self] conn in
                guard let self,self.active,self.clients.count<12 else{conn.cancel();return}
                let id=ObjectIdentifier(conn)
                self.clients[id]=conn
                conn.start(queue:.main)
                self.read(conn,Data())
                DispatchQueue.main.asyncAfter(deadline:.now()+2){[weak self,weak conn] in
                    if let conn{self?.finish(conn)}
                }
            }
            server.stateUpdateHandler={ [weak self] state in
                guard let self,self.active else{return}
                if case .failed = state{self.failure()}
                if case .ready = state{self.status("Waiting for browser")}
            }
            listener=server;server.start(queue:.main)
            let watch=Timer(timeInterval:5,repeats:true){[weak self] _ in
                guard let self else{return}
                if ProcessInfo.processInfo.systemUptime-self.lastContact>90{
                    self.stop();self.status("Browser disconnected")
                }
            }
            timer=watch;RunLoop.main.add(watch,forMode:.common)
        }catch{failure()}
    }
    private func failure(){stop();status("Browser unavailable. Reconnect from the website.")}
    func stop(){
        active=false;timer?.invalidate();timer=nil
        listener?.cancel();listener=nil
        for conn in clients.values{conn.cancel()}
        clients.removeAll()
    }
    deinit{stop()}
    private func finish(_ c:NWConnection){
        clients[ObjectIdentifier(c)]=nil;c.cancel()
    }
    private func read(_ c:NWConnection,_ prefix:Data){
        c.receive(minimumIncompleteLength:1,maximumLength:8192-prefix.count){[weak self] bytes,_,complete,error in
            guard let self,self.active,let bytes,error==nil else{c.cancel();return}
            let data=prefix+bytes
            if let end=data.range(of:Data("\r\n\r\n".utf8)) {
                let lines=String(decoding:data[..<end.lowerBound],as:UTF8.self)
                let result=self.response(lines)
                c.send(content:result,completion:.contentProcessed{[weak self] _ in self?.finish(c)})
            }else if complete || data.count>=8192 {self.finish(c)}
            else{self.read(c,data)}
        }
    }
    func response(_ request:String)->Data{
        let deny=Data("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        let lines=request.components(separatedBy:"\r\n")
        guard let first=lines.first,["GET /clock HTTP/1.1","OPTIONS /clock HTTP/1.1"].contains(first) else{return deny}
        var headers=[String:String]()
        for line in lines.dropFirst(){
            guard let i=line.firstIndex(of:":") else{return deny}
            let k=line[..<i].lowercased()
            guard headers[k]==nil else{return deny}
            headers[k]=line[line.index(after:i)...].trimmingCharacters(in:.whitespaces)
        }
        guard headers["host"]==Self.host,headers["origin"]==Self.origin else{return deny}
        let cors="Access-Control-Allow-Origin: \(Self.origin)\r\nVary: Origin\r\nCache-Control: no-store\r\nConnection: close\r\n"
        if first.hasPrefix("OPTIONS ") {
            guard headers["access-control-request-method"]=="GET" else{return deny}
            return Data(("HTTP/1.1 204 No Content\r\n"+cors+"Access-Control-Allow-Methods: GET\r\nAccess-Control-Allow-Headers: X-AbViz-Session\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Max-Age: 600\r\n\r\n").utf8)
        }
        guard headers["x-abviz-session"]==session,let value=snapshot(),let body=try? JSONEncoder().encode(value) else{return deny}
        lastContact=ProcessInfo.processInfo.systemUptime
        if !paired{paired=true;status("Browser linked")}
        return Data(("HTTP/1.1 200 OK\r\n"+cors+"Content-Type: application/json\r\nContent-Length: \(body.count)\r\n\r\n").utf8)+body
    }
}
