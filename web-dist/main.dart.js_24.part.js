((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,K,L,B={
d_n(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aT(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gX()
if(w.b(t)){s=t.d0(0,new B.bnK(),v,u)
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
B.aNa(s.h(0,"createdAt"))
l.push(new B.JE(r,q,p,o,B.aNa(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aNl(d.h(0,"currentSessionId"))
return new B.apA(l)},
aOq(d){var x=0,w=A.k(y._),v,u
var $async$aOq=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.ep("GET","/api/v1/auth/sessions"),$async$aOq)
case 3:v=u.d_n(f)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOq,w)},
aOt(d,e){var x=0,w=A.k(y.M),v,u,t
var $async$aOt=A.f(function(f,g){if(f===1)return A.h(g,w)
for(;;)switch(x){case 0:x=3
return A.c(d.ep("DELETE","/api/v1/auth/sessions/"+e),$async$aOt)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.aER(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOt,w)},
aOs(d){var x=0,w=A.k(y.S),v,u
var $async$aOs=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.ep("DELETE","/api/v1/auth/sessions"),$async$aOs)
case 3:v=u.aNd(f.h(0,"revoked"),0)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aOs,w)},
aNk(d,e){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):e},
aNl(d){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):null},
aNd(d,e){var x
if(A.eb(d))return d
if(typeof d=="number")return C.c.ai(d)
if(typeof d=="string"){x=A.dC(d,null)
return x==null?e:x}return e},
aNa(d){var x
if(d==null)return null
if(d instanceof A.b6)return d
if(typeof d=="number")return new A.b6(A.hR(C.c.ai(d),0,!0),0,!0).jF()
x=A.mY(A.m(d))
return x==null?null:x.jF()},
JE:function JE(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
apA:function apA(d){this.a=d},
bnK:function bnK(){},
d2c(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.b0J
break A}if("android"===w){x=K.BD
break A}if("web"===w){x=D.b0s
break A}x=D.b0a
break A}return x},
S6:function S6(d){this.a=d},
a22:function a22(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
buq:function buq(d){this.a=d},
bu8:function bu8(d){this.a=d},
bu9:function bu9(d,e){this.a=d
this.b=e},
bua:function bua(d,e){this.a=d
this.b=e},
bub:function bub(d){this.a=d},
bud:function bud(d,e){this.a=d
this.b=e},
bue:function bue(d,e){this.a=d
this.b=e},
buc:function buc(d){this.a=d},
buf:function buf(d){this.a=d},
bug:function bug(d){this.a=d},
buh:function buh(d){this.a=d},
bui:function bui(d){this.a=d},
buj:function buj(d){this.a=d},
buk:function buk(d){this.a=d},
bum:function bum(){},
bun:function bun(d){this.a=d},
bup:function bup(){},
buo:function buo(d){this.a=d},
bul:function bul(d,e){this.a=d
this.b=e},
BE:function BE(d,e,f,g,h){var _=this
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
B.JE.prototype={}
B.apA.prototype={}
B.S6.prototype={
Z(){return new B.a22(D.bo5)}}
B.a22.prototype={
ab(){this.ag()
$.av.p1$.push(new B.buq(this))},
kp(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$kp=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.t(new B.bu8(s))
u=4
p=s.c
p.toString
x=7
return A.c(B.aOq(A.V(p,!1,y.f).a),$async$kp)
case 7:r=e
if(s.c==null){x=1
break}s.t(new B.bu9(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.J(n)
if(p instanceof A.aG){q=p
if(s.c==null){x=1
break}s.t(new B.bua(s,q))}else{if(s.c==null){x=1
break}s.t(new B.bub(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$kp,w)},
DO(d){return this.bng(d)},
bng(d){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$DO=A.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.c(F.fh(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$DO)
case 3:if(!f||s.c==null){x=1
break}A.cy()
s.t(new B.bud(s,d))
u=5
o=s.c
o.toString
x=8
return A.c(B.aOt(A.V(o,!1,y.f).a,d.a),$async$DO)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.V(o,!1,y.D)
o=s.c
o.toString
A.ai(o,!1).bf()
x=11
return A.c(q.lH(),$async$DO)
case 11:A.rx("/login",y.z)
x=1
break
case 10:s.t(new B.bue(s,d))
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
break}s.t(new B.buf(s))
s.c.toString
A.X(p.gaN(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.bug(s))
s.c.toString
A.X("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DO,w)},
DP(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$DP=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.f||s.r!=null){x=1
break}p=s.c
p.toString
x=3
return A.c(F.fh(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$DP)
case 3:if(!e||s.c==null){x=1
break}A.cy()
s.t(new B.buh(s))
u=5
p=s.c
p.toString
x=8
return A.c(B.aOs(A.V(p,!1,y.f).a),$async$DP)
case 8:r=e
if(s.c==null){x=1
break}s.t(new B.bui(s))
s.c.toString
A.X("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
x=9
return A.c(s.kp(),$async$DP)
case 9:u=2
x=7
break
case 5:u=4
n=t.pop()
p=A.J(n)
if(p instanceof A.aG){q=p
if(s.c==null){x=1
break}s.t(new B.buj(s))
s.c.toString
A.X(q.gaN(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.buk(s))
s.c.toString
A.X("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DP,w)},
v(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.as(q,new B.bum(),A.aj(q).i("as<1>")).gT(0)
q=A.aH(d,C.bn,y.w).w
x=y.p
w=A.a([new B.BE(D.OM,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.bun(d),C.m,r),C.ai],x)
if(s.e)w.push(D.a25)
else{v=s.w
if(v!=null)w.push(new A.M(G.tg,A.U(A.a([A.o(v,r,r,r,r,r,C.wC,C.ac,r,r),C.aj,H.fH(!1,48,r,"Th\u1eed l\u1ea1i",s.gIi())],x),C.j,r,C.f,C.i,0,C.o),r))
else{v=s.d.length
if(v===0)w.push(D.bEC)
else{v=A.a([new A.bK(1,C.ag,F.fa(new B.buo(s),v,r,r,C.S,new B.bup(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.C(v,A.a([C.aj,H.fH(!0,48,D.b0K,t,u?r:s.gbnh())],x))}C.d.C(w,v)}}}return new A.dw(new A.aL(0,1/0,0,q.a.b*0.78),new A.M(D.Nd,A.U(w,C.az,r,C.f,C.w,0,C.o),r),r)}}
B.BE.prototype={
v(d){var x=this,w=null
return A.F(A.a([A.aM(x.c,x.f,w,w,19),C.bN,A.ae(A.o(x.d,w,w,w,w,w,E.jP,w,w,w),1),A.bP(w,w,w,I.BO,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.i,0,w,w)}}
var z=a.updateTypes(["a4<~>()","H(JE)"])
B.bnK.prototype={
$2(d,e){return new A.aY(A.m(d),e,y.I)},
$S:6}
B.buq.prototype={
$1(d){return this.a.kp()},
$S:1}
B.bu8.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bu9.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.bua.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaN()},
$S:0}
B.bub.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.bud.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.bue.prototype={
$0(){var x=this.a,w=x.d,v=A.aj(w).i("as<1>")
w=A.Z(new A.as(w,new B.buc(this.b),v),v.i("T.E"))
x.d=w
x.r=null},
$S:0}
B.buc.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.buf.prototype={
$0(){return this.a.r=null},
$S:0}
B.bug.prototype={
$0(){return this.a.r=null},
$S:0}
B.buh.prototype={
$0(){return this.a.f=!0},
$S:0}
B.bui.prototype={
$0(){return this.a.f=!1},
$S:0}
B.buj.prototype={
$0(){return this.a.f=!1},
$S:0}
B.buk.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bum.prototype={
$1(d){return!d.y},
$S:z+1}
B.bun.prototype={
$0(){return A.ai(this.a,!1).bf()},
$S:0}
B.bup.prototype={
$2(d,e){return C.ai},
$S:25}
B.buo.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.G(16),p=s.y,o=A.a3(p?C.m.j(0.45):C.O,C.p,1),n=B.d2c(s.d)
n=A.aM(n,p?C.r:C.a_,u,u,20)
x=y.p
w=A.a([new A.bK(1,C.ag,A.o(s.c,u,1,C.B,u,u,C.wD,u,u,u),u)],x)
if(p)C.d.C(w,A.a([G.a5,A.B(u,D.c7I,C.k,u,u,new A.x(C.m.j(0.16),u,u,A.G(6),u,u,C.n),u,u,u,u,E.kx,u,u,u)],x))
p=A.F(w,C.j,u,C.f,C.i,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.mM(v))
p=A.a([n,C.cJ,A.ae(A.U(A.a([p,G.cd,A.o(C.d.cO(w," \xb7 "),u,1,C.B,u,u,C.bP,u,u,u)],x),C.A,u,C.f,C.i,0,C.o),1)],x)
if(r===s.a)p.push(I.a28)
else p.push(A.bP(u,u,u,D.b2g,u,u,new B.bul(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.B(u,A.F(p,C.j,u,C.f,C.i,0,u,u),C.k,u,u,new A.x(C.H,u,o,q,u,u,C.n),u,u,u,u,D.aTG,u,u,u)},
$S:203}
B.bul.prototype={
$0(){return this.a.DO(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.a22.prototype,"gIi","kp",0)
x(w,"gbnh","DP",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a7,[B.JE,B.apA])
x(A.ko,[B.bnK,B.bup,B.buo])
w(B.S6,A.a0)
w(B.a22,A.a_)
x(A.hh,[B.buq,B.buc,B.bum])
x(A.jp,[B.bu8,B.bu9,B.bua,B.bub,B.bud,B.bue,B.buf,B.bug,B.buh,B.bui,B.buj,B.buk,B.bun,B.bul])
w(B.BE,A.K)})()
A.jg(b.typeUniverse,JSON.parse('{"S6":{"a0":[],"l":[]},"a22":{"a_":["S6"]},"BE":{"K":[],"l":[]}}'))
var y=(function rtii(){var x=A.N
return{f:x("mR"),D:x("kZ"),u:x("w<JE>"),s:x("w<p>"),p:x("w<l>"),j:x("Y<@>"),I:x("aY<p,@>"),G:x("aN<@,@>"),w:x("hH"),M:x("+current,ok(H,H)"),_:x("apA"),N:x("p"),z:x("@"),S:x("y"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.FN=new B.S6(null)
D.pL=new A.aF(6,6)
D.Mr=new A.aU(76e4)
D.MA=new A.D(0,18,0,0)
D.MI=new A.D(10,6,10,6)
D.aTG=new A.D(12,11,10,11)
D.tk=new A.D(14,9,14,9)
D.N5=new A.D(16,16,16,12)
D.Nd=new A.D(16,8,16,16)
D.Oj=new H.qt(0.22,C.a2,null)
D.b0a=new A.ad(63143,"MaterialIcons",!1)
D.OM=new A.ad(63144,"MaterialIcons",!1)
D.b0s=new A.ad(63551,"MaterialIcons",!1)
D.b0J=new A.ad(983167,"MaterialIcons",!1)
D.b0K=new A.ad(983172,"MaterialIcons",!1)
D.b2g=new A.a9(L.jp,18,C.ad,null,null,null)
D.Pr=new A.a9(C.jn,15,C.m,null,null,null)
D.aAW=new A.b(0.0784313725490196,1,1,1,C.b)
D.bfF=x([D.aAW,C.ee],A.N("w<b>"))
D.PX=new A.ak(C.ab,C.ah,C.l,D.bfF,null,null)
D.bo5=x([],y.u)
D.aT7=new A.D(0,32,0,32)
D.a25=new A.M(D.aT7,E.nU,null)
D.c7q=new A.a1("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.he,null,null,null,null,null,null,null,null)
D.ahk=new A.dk(C.z,null,null,D.c7q,null)
D.bEC=new A.M(E.oz,D.ahk,null)
D.E8=new A.bG(null,48,null,null)
D.a8r=new A.r(!0,C.r,null,null,null,null,12,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bXS=new A.r(!0,C.r,null,null,null,null,8.5,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.c7I=new A.a1("HI\u1ec6N T\u1ea0I",null,D.bXS,null,null,null,null,null,null,null,null)})()};
(a=>{a["XOJkqEM/sdRGCtr7LkakA0fYIzU="]=a.current})($__dart_deferred_initializers__);