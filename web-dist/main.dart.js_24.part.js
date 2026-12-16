((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,K,L,B={
d_C(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aT(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gX()
if(w.b(t)){s=t.d2(0,new B.bnS(),v,u)
r=s.h(0,"id")
r=typeof r=="string"&&C.e.P(r).length!==0?C.e.P(r):""
q=s.h(0,"deviceId")
if(typeof q=="string"&&C.e.P(q).length!==0)C.e.P(q)
q=s.h(0,"deviceName")
q=typeof q=="string"&&C.e.P(q).length!==0?C.e.P(q):"Thi\u1ebft b\u1ecb"
p=s.h(0,"platform")
p=typeof p=="string"&&C.e.P(p).length!==0?C.e.P(p):null
o=s.h(0,"appVersion")
if(typeof o=="string"&&C.e.P(o).length!==0)C.e.P(o)
o=s.h(0,"ip")
o=typeof o=="string"&&C.e.P(o).length!==0?C.e.P(o):null
n=s.h(0,"userAgent")
if(typeof n=="string"&&C.e.P(n).length!==0)C.e.P(n)
B.aNf(s.h(0,"createdAt"))
l.push(new B.JG(r,q,p,o,B.aNf(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aNq(d.h(0,"currentSessionId"))
return new B.apE(l)},
aOw(d){var x=0,w=A.k(y._),v,u
var $async$aOw=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.er("GET","/api/v1/auth/sessions"),$async$aOw)
case 3:v=u.d_C(f)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOw,w)},
aOz(d,e){var x=0,w=A.k(y.M),v,u,t
var $async$aOz=A.f(function(f,g){if(f===1)return A.h(g,w)
for(;;)switch(x){case 0:x=3
return A.c(d.er("DELETE","/api/v1/auth/sessions/"+e),$async$aOz)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.aEV(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOz,w)},
aOy(d){var x=0,w=A.k(y.S),v,u
var $async$aOy=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.er("DELETE","/api/v1/auth/sessions"),$async$aOy)
case 3:v=u.aNi(f.h(0,"revoked"),0)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOy,w)},
aNp(d,e){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):e},
aNq(d){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):null},
aNi(d,e){var x
if(A.eb(d))return d
if(typeof d=="number")return C.c.ai(d)
if(typeof d=="string"){x=A.dD(d,null)
return x==null?e:x}return e},
aNf(d){var x
if(d==null)return null
if(d instanceof A.b7)return d
if(typeof d=="number")return new A.b7(A.hR(C.c.ai(d),0,!0),0,!0).jG()
x=A.mZ(A.m(d))
return x==null?null:x.jG()},
JG:function JG(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
apE:function apE(d){this.a=d},
bnS:function bnS(){},
d2r(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.b1b
break A}if("android"===w){x=K.BO
break A}if("web"===w){x=D.b0V
break A}x=D.b0C
break A}return x},
S6:function S6(d){this.a=d},
a24:function a24(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
bux:function bux(d){this.a=d},
buf:function buf(d){this.a=d},
bug:function bug(d,e){this.a=d
this.b=e},
buh:function buh(d,e){this.a=d
this.b=e},
bui:function bui(d){this.a=d},
buk:function buk(d,e){this.a=d
this.b=e},
bul:function bul(d,e){this.a=d
this.b=e},
buj:function buj(d){this.a=d},
bum:function bum(d){this.a=d},
bun:function bun(d){this.a=d},
buo:function buo(d){this.a=d},
bup:function bup(d){this.a=d},
buq:function buq(d){this.a=d},
bur:function bur(d){this.a=d},
but:function but(){},
buu:function buu(d){this.a=d},
buw:function buw(){},
buv:function buv(d){this.a=d},
bus:function bus(d,e){this.a=d
this.b=e},
BG:function BG(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h}},D,I,F,G,H,E
J=c[1]
A=c[0]
C=c[2]
K=c[38]
L=c[35]
B=a.updateHolder(c[20],B)
D=c[25]
I=c[31]
F=c[10]
G=c[29]
H=c[6]
E=c[27]
B.JG.prototype={}
B.apE.prototype={}
B.S6.prototype={
Z(){return new B.a24(D.box)}}
B.a24.prototype={
ab(){this.af()
$.au.p1$.push(new B.bux(this))},
kr(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$kr=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.t(new B.buf(s))
u=4
p=s.c
p.toString
x=7
return A.c(B.aOw(A.W(p,!1,y.f).a),$async$kr)
case 7:r=e
if(s.c==null){x=1
break}s.t(new B.bug(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.J(n)
if(p instanceof A.aG){q=p
if(s.c==null){x=1
break}s.t(new B.buh(s,q))}else{if(s.c==null){x=1
break}s.t(new B.bui(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$kr,w)},
DP(d){return this.bnu(d)},
bnu(d){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$DP=A.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.c(F.fh(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$DP)
case 3:if(!f||s.c==null){x=1
break}A.cz()
s.t(new B.buk(s,d))
u=5
o=s.c
o.toString
x=8
return A.c(B.aOz(A.W(o,!1,y.f).a,d.a),$async$DP)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.W(o,!1,y.D)
o=s.c
o.toString
A.ah(o,!1).bd()
x=11
return A.c(q.lJ(),$async$DP)
case 11:A.rz("/login",y.z)
x=1
break
case 10:s.t(new B.bul(s,d))
s.c.toString
A.X("\u0110\xe3 thu h\u1ed3i phi\xean \u0111\u0103ng nh\u1eadp.",!1,null)
u=2
x=7
break
case 5:u=4
k=t.pop()
o=A.J(k)
if(o instanceof A.aG){p=o
if(s.c==null){x=1
break}s.t(new B.bum(s))
s.c.toString
A.X(p.gaO(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.bun(s))
s.c.toString
A.X("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DP,w)},
DQ(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$DQ=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.f||s.r!=null){x=1
break}p=s.c
p.toString
x=3
return A.c(F.fh(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$DQ)
case 3:if(!e||s.c==null){x=1
break}A.cz()
s.t(new B.buo(s))
u=5
p=s.c
p.toString
x=8
return A.c(B.aOy(A.W(p,!1,y.f).a),$async$DQ)
case 8:r=e
if(s.c==null){x=1
break}s.t(new B.bup(s))
s.c.toString
A.X("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
x=9
return A.c(s.kr(),$async$DQ)
case 9:u=2
x=7
break
case 5:u=4
n=t.pop()
p=A.J(n)
if(p instanceof A.aG){q=p
if(s.c==null){x=1
break}s.t(new B.buq(s))
s.c.toString
A.X(q.gaO(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.bur(s))
s.c.toString
A.X("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DQ,w)},
v(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.as(q,new B.but(),A.aj(q).i("as<1>")).gT(0)
q=A.aH(d,C.bn,y.w).w
x=y.p
w=A.a([new B.BG(D.OZ,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.buu(d),C.m,r),C.ai],x)
if(s.e)w.push(D.a2g)
else{v=s.w
if(v!=null)w.push(new A.M(G.tn,A.U(A.a([A.o(v,r,r,r,r,r,C.wK,C.ac,r,r),C.aj,H.fH(!1,48,r,"Th\u1eed l\u1ea1i",s.gIi())],x),C.j,r,C.f,C.i,0,C.o),r))
else{v=s.d.length
if(v===0)w.push(D.bF8)
else{v=A.a([new A.bK(1,C.ag,F.fa(new B.buv(s),v,r,r,C.S,new B.buw(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.C(v,A.a([C.aj,H.fH(!0,48,D.b1c,t,u?r:s.gbnv())],x))}C.d.C(w,v)}}}return new A.dw(new A.aL(0,1/0,0,q.a.b*0.78),new A.M(D.Nq,A.U(w,C.az,r,C.f,C.w,0,C.o),r),r)}}
B.BG.prototype={
v(d){var x=this,w=null
return A.F(A.a([A.aM(x.c,x.f,w,w,19),C.bN,A.ae(A.o(x.d,w,w,w,w,w,E.jU,w,w,w),1),A.bP(w,w,w,I.BZ,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.i,0,w,w)}}
var z=a.updateTypes(["a4<~>()","H(JG)"])
B.bnS.prototype={
$2(d,e){return new A.aY(A.m(d),e,y.I)},
$S:6}
B.bux.prototype={
$1(d){return this.a.kr()},
$S:1}
B.buf.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bug.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.buh.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaO()},
$S:0}
B.bui.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.buk.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.bul.prototype={
$0(){var x=this.a,w=x.d,v=A.aj(w).i("as<1>")
w=A.Z(new A.as(w,new B.buj(this.b),v),v.i("T.E"))
x.d=w
x.r=null},
$S:0}
B.buj.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.bum.prototype={
$0(){return this.a.r=null},
$S:0}
B.bun.prototype={
$0(){return this.a.r=null},
$S:0}
B.buo.prototype={
$0(){return this.a.f=!0},
$S:0}
B.bup.prototype={
$0(){return this.a.f=!1},
$S:0}
B.buq.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bur.prototype={
$0(){return this.a.f=!1},
$S:0}
B.but.prototype={
$1(d){return!d.y},
$S:z+1}
B.buu.prototype={
$0(){return A.ah(this.a,!1).bd()},
$S:0}
B.buw.prototype={
$2(d,e){return C.ai},
$S:25}
B.buv.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.G(16),p=s.y,o=A.a3(p?C.m.j(0.45):C.O,C.p,1),n=B.d2r(s.d)
n=A.aM(n,p?C.r:C.a_,u,u,20)
x=y.p
w=A.a([new A.bK(1,C.ag,A.o(s.c,u,1,C.B,u,u,C.wL,u,u,u),u)],x)
if(p)C.d.C(w,A.a([G.a5,A.B(u,D.c8g,C.k,u,u,new A.x(C.m.j(0.16),u,u,A.G(6),u,u,C.n),u,u,u,u,E.kD,u,u,u)],x))
p=A.F(w,C.j,u,C.f,C.i,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.mN(v))
p=A.a([n,C.cJ,A.ae(A.U(A.a([p,G.cd,A.o(C.d.cQ(w," \xb7 "),u,1,C.B,u,u,C.bP,u,u,u)],x),C.A,u,C.f,C.i,0,C.o),1)],x)
if(r===s.a)p.push(I.a2j)
else p.push(A.bP(u,u,u,D.b2J,u,u,new B.bus(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.B(u,A.F(p,C.j,u,C.f,C.i,0,u,u),C.k,u,u,new A.x(C.H,u,o,q,u,u,C.n),u,u,u,u,D.aU7,u,u,u)},
$S:203}
B.bus.prototype={
$0(){return this.a.DP(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.a24.prototype,"gIi","kr",0)
x(w,"gbnv","DQ",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a8,[B.JG,B.apE])
x(A.ko,[B.bnS,B.buw,B.buv])
w(B.S6,A.a1)
w(B.a24,A.a_)
x(A.hh,[B.bux,B.buj,B.but])
x(A.jq,[B.buf,B.bug,B.buh,B.bui,B.buk,B.bul,B.bum,B.bun,B.buo,B.bup,B.buq,B.bur,B.buu,B.bus])
w(B.BG,A.K)})()
A.jg(b.typeUniverse,JSON.parse('{"S6":{"a1":[],"l":[]},"a24":{"a_":["S6"]},"BG":{"K":[],"l":[]}}'))
var y=(function rtii(){var x=A.N
return{f:x("mS"),D:x("l_"),u:x("w<JG>"),s:x("w<p>"),p:x("w<l>"),j:x("Y<@>"),I:x("aY<p,@>"),G:x("aN<@,@>"),w:x("hH"),M:x("+current,ok(H,H)"),_:x("apE"),N:x("p"),z:x("@"),S:x("y"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.G1=new B.S6(null)
D.pS=new A.aD(6,6)
D.ME=new A.aU(76e4)
D.MN=new A.D(0,18,0,0)
D.MV=new A.D(10,6,10,6)
D.aU7=new A.D(12,11,10,11)
D.tr=new A.D(14,9,14,9)
D.Ni=new A.D(16,16,16,12)
D.Nq=new A.D(16,8,16,16)
D.Ow=new H.qt(0.22,C.a2,null)
D.b0C=new A.ad(63143,"MaterialIcons",!1)
D.OZ=new A.ad(63144,"MaterialIcons",!1)
D.b0V=new A.ad(63551,"MaterialIcons",!1)
D.b1b=new A.ad(983167,"MaterialIcons",!1)
D.b1c=new A.ad(983172,"MaterialIcons",!1)
D.b2J=new A.aa(L.jr,18,C.ad,null,null,null)
D.PE=new A.aa(C.jp,15,C.m,null,null,null)
D.aBb=new A.b(0.0784313725490196,1,1,1,C.b)
D.bg5=x([D.aBb,C.ee],A.N("w<b>"))
D.Q9=new A.ak(C.ab,C.ah,C.l,D.bg5,null,null)
D.box=x([],y.u)
D.aTz=new A.D(0,32,0,32)
D.a2g=new A.M(D.aTz,E.nZ,null)
D.c7Z=new A.a2("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.he,null,null,null,null,null,null,null,null)
D.ahv=new A.dk(C.z,null,null,D.c7Z,null)
D.bF8=new A.M(E.oE,D.ahv,null)
D.El=new A.bG(null,48,null,null)
D.a8A=new A.r(!0,C.r,null,null,null,null,12,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bYq=new A.r(!0,C.r,null,null,null,null,8.5,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.c8g=new A.a2("HI\u1ec6N T\u1ea0I",null,D.bYq,null,null,null,null,null,null,null,null)})()};
(a=>{a["OALfhc7wNea1nQX5GQizDT0JCKI="]=a.current})($__dart_deferred_initializers__);