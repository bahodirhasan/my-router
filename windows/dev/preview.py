"""Shows the screens in a browser with made-up data: python dev/preview.py, then http://localhost:8123"""
import http.server, json, pathlib, time
UI = pathlib.Path(__file__).parent.parent / "src" / "ui.html"
now = int(time.time())
def dev(ip, n, host, alias, port, wifi, online, t): return dict(ip="192.168.100.%d" % ip, mac="aa:bb:cc:00:00:%02x" % n, port=port, wifi=wifi, online=online, connectedTime=t, hostName=host, alias=alias, lease=0)
live = dict(time=now, devices=[dev(5,1,"iPhone","Ali","SSID5",True,True,"1:18"), dev(6,2,"DESKTOP-PC","","LAN1",False,True,"3:02"), dev(7,3,"webOSTV","Zal TV","SSID1",True,True,"26:40"),
    dev(8,4,"<b>Galaxy</b>-A52","","SSID5",True,True,"0:07"), dev(9,5,"--","--","SSID2",True,True,"0:31"), dev(10,6,"iPad","","SSID5",True,False,"--"), dev(11,7,"EPSON-L3250","Printer","SSID1",True,False,"--")],
    optic=dict(status="ok", tx="2.31", rx="-24.94", voltage="3300", temperature="44"), wan=dict(name="1_INTERNET_R_VID_10", connected=True, ip="10.20.30.40", gateway="10.20.0.1", uptime=219600),
    links=[dict(cable=True, mbps=100, ip="192.168.100.6", used=True), dict(cable=False, mbps=866, ip="192.168.100.66", used=False)], lastSeen={"aa:bb:cc:00:00:06": now-7300, "aa:bb:cc:00:00:07": now-200000})
net = lambda i, s, b, p: dict(instance=i, enabled=True, ssid=s, advertised=True, max_clients=32, maxClients=32, security="11i", password="namuna-parol", band=b, primary=p)
rest = dict(wlans=[net(1,"Uy","2.4 GHz",True), net(5,"Uy 5G","5 GHz",True), net(2,"Mehmon","2.4 GHz",False)], radios=[dict(band="2.4 GHz",mode="11bgn",channel=0,power=100,width=0), dict(band="5 GHz",mode="11ac",channel=149,power=100,width=3)],
    info=dict(model="EG8145V5", serial="NAMUNA123", hardware="15AD.A", software="V5R020"), blocked=[dict(mac="aa:bb:cc:00:00:09", wifi=True, networks=["SSID-1","SSID-5"])])
SHIM = """<script>const Q=new URLSearchParams(location.search),F=%s,NEWS=F.news;F.state={connected:!Q.has('locked'),version:'0.6.0',update:{phase:Q.get('update')||'newest',version:Q.has('update')?'0.7.0':''},news:Q.has('news')?NEWS:[],allNews:NEWS,systemLang:'en',settings:{lang:Q.get('lang')||'uz',theme:Q.get('theme')||'dark',routers:Q.has('login')?[]:[{id:'1',name:'Uy routeri',host:'192.168.100.1',user:'root'},{id:'2',name:'Ofis',host:'192.168.1.1',user:'root'}],current:'1',favorites:['aa:bb:cc:00:00:01'],lastSeen:{},saved:Q.has('login')?[]:['1']}};
window.ipc={postMessage(t){const m=JSON.parse(t);let d=F.state,e;if(m.cmd=='live'||m.cmd=='rest')d=F[m.cmd];if(m.cmd=='live')F.live.time+=20;if(m.cmd=='qr')d={size:21,path:'M0 0h7v7h-7zM14 0h7v7h-7zM0 14h7v7h-7zM9 9h3v3h-3z'};if(m.cmd=='signin')e='login';if(m.cmd=='resume'&&Q.has('locked'))e='unreachable';if(m.cmd=='savedpassword'){if(Q.has('nopin'))e='nopin';else d={user:'root',password:'namuna-parol'}}if(m.cmd=='installupdate')e='update';if(m.cmd=='set'){const s=F.state.settings;if(m.args.key=='favorite'){const i=s.favorites.indexOf(m.args.value);i<0?s.favorites.push(m.args.value):s.favorites.splice(i,1)}else s[m.args.key]=m.args.value}setTimeout(()=>reply(e?{id:m.id,error:e}:{id:m.id,data:d}),30)}}</script>""" % json.dumps(dict(live=live, rest=rest, news=json.loads((UI.parent / 'changes.json').read_text('utf8')))).replace("<", "\\u003c")
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        b = UI.read_text("utf8").replace("<script>", SHIM + "<script>", 1).encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", 8123), H).serve_forever()
