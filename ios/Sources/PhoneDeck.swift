import AuthenticationServices
import CryptoKit
import MediaPlayer
import UIKit

/// The iPhone's DeckLink: the Mac's (Apple Events to Spotify and Music) as iOS allows it.
///   - Apple Music: the Music app's system player, read locally at the Mac's polling rate,
///     with the song's BPM when the library has it (the Mac reads the same field).
///   - Spotify: its Web API. Readings arrive every second or so; between them the deck sends
///     the extrapolated position at the Mac's rate, because LiveClock only carries a reading
///     0.32 s forward.
/// The UI owns this object. All public methods and both callbacks run on main.
final class DeckLink {
    var update:((DeckState)->Void)?
    var notice:((String)->Void)?
    private var source:MusicSource?
    private var connection=UUID()
    private var timer:Timer?
    private let spotify=SpotifyWeb.shared

    deinit {timer?.invalidate()}

    func disconnect(){
        connection=UUID();timer?.invalidate();timer=nil;source=nil
        spotify.forget()
    }
    func connect(_ source:MusicSource,link:TrackLink?=nil){
        disconnect()
        guard source != .output else{return}
        guard link==nil || link?.source==source else{
            notice?("Select the matching music app for this link.")
            return
        }
        self.source=source
        let token=connection
        switch source {
        case .apple: connectMusic(link,token)
        case .spotify: connectSpotify(link,token)
        case .output: break
        }
    }
    func toggle(){
        switch source {
        case .apple:
            let p=MPMusicPlayerController.systemMusicPlayer
            if p.playbackState == .playing {p.pause()} else {p.play()}
            poll()
        case .spotify: spotify.command(.toggle){[weak self] in self?.report($0)}
        default: break
        }
    }
    func seek(_ seconds:Double){
        switch source {
        case .apple: MPMusicPlayerController.systemMusicPlayer.currentPlaybackTime=max(0,seconds);poll()
        case .spotify: spotify.command(.seek(seconds)){[weak self] in self?.report($0)}
        default: break
        }
    }
    func skip(_ direction:Int){
        switch source {
        case .apple:
            let p=MPMusicPlayerController.systemMusicPlayer
            if direction>0 {p.skipToNextItem()} else {p.skipToPreviousItem()}
            poll()
        case .spotify: spotify.command(direction>0 ? .next:.previous){[weak self] in self?.report($0)}
        default: break
        }
    }
    /// Shows the player app (the Mac brings it to the front).
    func reveal(){
        guard let source else{return}
        let url=URL(string:source == .spotify ? "spotify://":"music://")!
        UIApplication.shared.open(url){ [weak self] ok in
            if !ok {self?.notice?("Install \(source.rawValue) on this iPhone, then reconnect.")}
        }
    }

    private func report(_ message:String?){if let message{notice?(message)}}

    // MARK: Apple Music

    private func connectMusic(_ link:TrackLink?,_ token:UUID){
        notice?("Connecting to Apple Music…")
        let go={ [weak self] in
            guard let self,self.connection==token else{return}
            guard MPMediaLibrary.authorizationStatus() == .authorized else{
                self.notice?("Allow Media & Apple Music for AbViz Flow in Settings, then reconnect.")
                return
            }
            if let link {
                // Music opens the selection; as on the Mac, press Play there.
                UIApplication.shared.open(link.url)
            }
            let player=MPMusicPlayerController.systemMusicPlayer
            player.beginGeneratingPlaybackNotifications()
            self.schedule(token)
            self.poll()
        }
        if MPMediaLibrary.authorizationStatus() == .notDetermined {
            MPMediaLibrary.requestAuthorization{ _ in DispatchQueue.main.async(execute:go) }
        } else {go()}
    }
    private var lastMusic=""
    private func poll(){
        guard source == .apple else{return}
        let player=MPMusicPlayerController.systemMusicPlayer
        let now=ProcessInfo.processInfo.systemUptime
        guard let item=player.nowPlayingItem else{
            if lastMusic != "none" {lastMusic="none";notice?("Play a song in the Music app.")}
            update?(DeckState(title:"",artist:"",duration:0,position:0,playing:false,timestamp:now,id:""))
            return
        }
        if lastMusic != "item" {lastMusic="item";notice?("")}
        let id=item.playbackStoreID.isEmpty ? String(item.persistentID):item.playbackStoreID
        let bpm=item.beatsPerMinute>0 ? Double(item.beatsPerMinute):nil
        let position=player.currentPlaybackTime
        update?(DeckState(title:item.title ?? "Apple Music",artist:item.artist ?? "",duration:max(0,item.playbackDuration),
                          position:position.isFinite ? max(0,position):0,playing:player.playbackState == .playing,
                          timestamp:now,id:id,bpm:bpm))
    }

    // MARK: Spotify

    private func connectSpotify(_ link:TrackLink?,_ token:UUID){
        guard SpotifyWeb.clientID != nil else{
            notice?("Spotify isn't set up in this build yet.")
            return
        }
        notice?("Connecting to Spotify…")
        spotify.signIn{ [weak self] error in
            guard let self,self.connection==token else{return}
            if let error {self.notice?(error);return}
            if let link {
                if let track=link.spotifyTrack {
                    self.spotify.command(.play(track)){[weak self] in self?.report($0)}
                } else {
                    UIApplication.shared.open(link.url)
                }
            }
            self.notice?("")
            self.schedule(token)
        }
    }

    // MARK: Clock

    /// The Mac's DeckSession pace: 1/16 s while playing, 1/8 s while paused.
    private func schedule(_ token:UUID){
        timer?.invalidate()
        let t=Timer(timeInterval:1.0/16.0,repeats:true){ [weak self] _ in
            guard let self,self.connection==token else{return}
            switch self.source {
            case .apple: self.poll()
            case .spotify:
                self.spotify.refreshIfDue{ [weak self] message in
                    guard let self,self.connection==token else{return}
                    if let message {self.notice?(message)}
                }
                if let state=self.spotify.state(at:ProcessInfo.processInfo.systemUptime) {self.update?(state)}
            default: break
            }
        }
        RunLoop.main.add(t,forMode:.common);timer=t
    }
}

/// Spotify's Web API: sign-in on Spotify's own page (PKCE, no client secret), the refresh token
/// in the iPhone's Keychain, and one reading of the player every second or so.
final class SpotifyWeb:NSObject,ASWebAuthenticationPresentationContextProviding {
    static let shared=SpotifyWeb()
    /// The Spotify app registered for AbViz Flow (Info.plist `SpotifyClientID`). A client ID is
    /// public: PKCE needs no secret.
    static var clientID:String? {
        let id=Bundle.main.object(forInfoDictionaryKey:"SpotifyClientID") as? String
        return (id?.isEmpty ?? true) ? nil:id
    }
    static let redirect="abviz-flow://spotify-callback"
    private static let scopes="user-read-currently-playing user-read-playback-state user-modify-playback-state"

    enum Command {case toggle,next,previous,seek(Double),play(String)}

    private var access:String?
    private var expires=Date.distantPast
    private var session:ASWebAuthenticationSession?
    // The last reading: position at `readAt` (system uptime).
    private var reading:(DeckState,Double)?
    private var nextRead=0.0
    private var inFlight=false
    private var backoff=0.0

    func forget(){reading=nil;nextRead=0;inFlight=false}

    // MARK: Sign-in

    func signIn(_ done:@escaping(String?)->Void){
        if Keychain.load() != nil {
            refreshToken{ ok in
                if ok {done(nil)} else {self.authorize(done)}
            }
        } else {authorize(done)}
    }
    func signOut(){Keychain.delete();access=nil;expires = .distantPast;reading=nil}
    var signedIn:Bool {Keychain.load() != nil}

    private func authorize(_ done:@escaping(String?)->Void){
        guard let clientID=Self.clientID else{done("Spotify isn't set up in this build yet.");return}
        let verifier=String((0..<64).map{_ in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".randomElement()!})
        let challenge=Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
        var parts=URLComponents(string:"https://accounts.spotify.com/authorize")!
        parts.queryItems=[.init(name:"client_id",value:clientID),.init(name:"response_type",value:"code"),
                          .init(name:"redirect_uri",value:Self.redirect),.init(name:"code_challenge_method",value:"S256"),
                          .init(name:"code_challenge",value:challenge),.init(name:"scope",value:Self.scopes)]
        let s=ASWebAuthenticationSession(url:parts.url!,callbackURLScheme:"abviz-flow"){ [weak self] url,error in
            DispatchQueue.main.async{
                guard let self else{return}
                self.session=nil
                if let error {
                    let cancelled=(error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    done(cancelled ? "Spotify isn't connected.":"Spotify didn't connect. Try again.")
                    return
                }
                let items=url.flatMap{URLComponents(url:$0,resolvingAgainstBaseURL:false)?.queryItems} ?? []
                guard let code=items.first(where:{$0.name=="code"})?.value else{
                    done("Spotify didn't connect. Try again.");return
                }
                self.token(["grant_type":"authorization_code","code":code,"redirect_uri":Self.redirect,
                            "client_id":clientID,"code_verifier":verifier]){ ok in
                    done(ok ? nil:"Spotify didn't connect. Try again.")
                }
            }
        }
        s.presentationContextProvider=self
        s.prefersEphemeralWebBrowserSession=false
        session=s
        if !s.start() {done("Spotify's sign-in couldn't open.")}
    }
    func presentationAnchor(for session:ASWebAuthenticationSession)->ASPresentationAnchor {
        let scenes=UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}
        return scenes.flatMap{$0.windows}.first{$0.isKeyWindow} ?? ASPresentationAnchor()
    }
    private func refreshToken(_ done:@escaping(Bool)->Void){
        guard let refresh=Keychain.load(),let clientID=Self.clientID else{done(false);return}
        token(["grant_type":"refresh_token","refresh_token":refresh,"client_id":clientID]){ ok in
            done(ok)
        }
    }
    private func token(_ form:[String:String],_ done:@escaping(Bool)->Void){
        var r=URLRequest(url:URL(string:"https://accounts.spotify.com/api/token")!)
        r.httpMethod="POST"
        r.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        var body=URLComponents();body.queryItems=form.map{.init(name:$0.key,value:$0.value)}
        r.httpBody=body.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B").data(using:.utf8)
        URLSession.shared.dataTask(with:r){ data,response,_ in
            let status=(response as? HTTPURLResponse)?.statusCode ?? 0
            let json=data.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]}
            DispatchQueue.main.async{
                guard status==200,let json,let access=json["access_token"] as? String else{
                    if form["grant_type"]=="refresh_token" && (status==400 || status==401) {Keychain.delete()}
                    done(false);return
                }
                self.access=access
                self.expires=Date().addingTimeInterval(Double(json["expires_in"] as? Int ?? 3600)-60)
                if let refresh=json["refresh_token"] as? String {Keychain.save(refresh)}
                done(true)
            }
        }.resume()
    }
    private func withAccess(_ go:@escaping(String?)->Void){
        if let access,Date()<expires {go(access);return}
        refreshToken{ ok in go(ok ? self.access:nil) }
    }

    // MARK: Player

    /// Reads the player about once a second (twice as slowly while paused), at most one request
    /// at a time, backing off when Spotify asks.
    func refreshIfDue(_ message:@escaping(String?)->Void){
        let now=ProcessInfo.processInfo.systemUptime
        guard !inFlight,now>=nextRead else{return}
        inFlight=true
        withAccess{ [weak self] access in
            guard let self else{return}
            guard let access else{self.inFlight=false;self.nextRead=now+3;message("Sign in to Spotify again.");return}
            var r=URLRequest(url:URL(string:"https://api.spotify.com/v1/me/player?additional_types=track,episode")!)
            r.setValue("Bearer "+access,forHTTPHeaderField:"Authorization")
            let sent=ProcessInfo.processInfo.systemUptime
            URLSession.shared.dataTask(with:r){ data,response,_ in
                let got=ProcessInfo.processInfo.systemUptime
                let status=(response as? HTTPURLResponse)?.statusCode ?? 0
                let retry=Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 5
                let json=data.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]}
                DispatchQueue.main.async{
                    self.inFlight=false
                    switch status {
                    case 200:
                        self.backoff=0
                        let state=Self.parse(json,at:(sent+got)/2)
                        self.reading=state.map{($0,$0.timestamp)}
                        self.nextRead=got+((state?.playing ?? false) ? 1.0:2.0)
                        message(state==nil ? "Play something in Spotify.":"")
                    case 204:
                        self.reading=nil;self.nextRead=got+2
                        message("Play something in Spotify on any device.")
                    case 401:
                        self.access=nil;self.nextRead=got
                    case 429:
                        self.backoff=max(retry,self.backoff*2,5);self.nextRead=got+self.backoff
                    default:
                        self.nextRead=got+3
                    }
                }
            }.resume()
        }
    }
    private static func parse(_ j:[String:Any]?,at stamp:Double)->DeckState? {
        guard let j,let item=j["item"] as? [String:Any],let id=item["id"] as? String ?? item["uri"] as? String else{return nil}
        let artists=(item["artists"] as? [[String:Any]])?.compactMap{$0["name"] as? String}.joined(separator:", ")
        let show=(item["show"] as? [String:Any])?["name"] as? String
        return DeckState(title:item["name"] as? String ?? "Spotify",artist:artists ?? show ?? "",
                         duration:Double(item["duration_ms"] as? Int ?? 0)/1000,
                         position:Double(j["progress_ms"] as? Int ?? 0)/1000,
                         playing:j["is_playing"] as? Bool ?? false,timestamp:stamp,id:id)
    }
    /// The last reading carried to `t`: what LiveClock gets between readings.
    func state(at t:Double)->DeckState? {
        guard let (s,read)=reading else{return nil}
        guard s.playing else{return DeckState(title:s.title,artist:s.artist,duration:s.duration,position:s.position,playing:false,timestamp:t,id:s.id)}
        let p=s.position+max(0,t-read)
        return DeckState(title:s.title,artist:s.artist,duration:s.duration,position:s.duration>0 ? min(s.duration,p):p,
                         playing:true,timestamp:t,id:s.id)
    }

    func command(_ c:Command,_ done:@escaping(String?)->Void){
        withAccess{ [weak self] access in
            guard let self,let access else{done("Sign in to Spotify again.");return}
            let (method,path):(String,String)
            var body:Data?
            switch c {
            case .toggle: (method,path)=("PUT",(self.reading?.0.playing ?? false) ? "/me/player/pause":"/me/player/play")
            case .next: (method,path)=("POST","/me/player/next")
            case .previous: (method,path)=("POST","/me/player/previous")
            case .seek(let s): (method,path)=("PUT","/me/player/seek?position_ms=\(Int(max(0,s)*1000))")
            case .play(let uri):
                (method,path)=("PUT","/me/player/play")
                body=try? JSONSerialization.data(withJSONObject:["uris":[uri]])
            }
            var r=URLRequest(url:URL(string:"https://api.spotify.com/v1"+path)!)
            r.httpMethod=method;r.httpBody=body
            r.setValue("Bearer "+access,forHTTPHeaderField:"Authorization")
            if body != nil {r.setValue("application/json",forHTTPHeaderField:"Content-Type")}
            URLSession.shared.dataTask(with:r){ _,response,_ in
                let status=(response as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async{
                    self.nextRead=0 // read the result right away
                    switch status {
                    case 200...299: done(nil)
                    case 403: done("Playback controls need Spotify Premium. Use the Spotify app.")
                    case 404: done("Open Spotify and play something first.")
                    default: done("Spotify didn't respond. Try again.")
                    }
                }
            }.resume()
        }
    }
}

/// The refresh token, in this iPhone's Keychain only.
enum Keychain {
    private static let query:[String:Any]=[kSecClass as String:kSecClassGenericPassword,
                                           kSecAttrService as String:"AbViz Flow",
                                           kSecAttrAccount as String:"spotify-refresh-token"]
    static func load()->String? {
        var q=query;q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        var out:AnyObject?
        guard SecItemCopyMatching(q as CFDictionary,&out)==errSecSuccess,let d=out as? Data else{return nil}
        return String(data:d,encoding:.utf8)
    }
    static func save(_ token:String){
        delete()
        var q=query;q[kSecValueData as String]=Data(token.utf8)
        q[kSecAttrAccessible as String]=kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary,nil)
    }
    static func delete(){SecItemDelete(query as CFDictionary)}
}
