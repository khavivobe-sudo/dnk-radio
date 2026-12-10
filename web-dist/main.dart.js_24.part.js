((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,K,B={
czS(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aZ(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gY()
if(w.b(t)){s=t.cP(0,new B.b7F(),v,u)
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
B.aCb(s.h(0,"createdAt"))
l.push(new B.EB(r,q,p,o,B.aCb(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aCn(d.h(0,"currentSessionId"))
return new B.aie(l)},
aDm(d){var x=0,w=A.l(y._),v,u
var $async$aDm=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e1("GET","/api/v1/auth/sessions"),$async$aDm)
case 3:v=u.czS(f)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDm,w)},
aDp(d,e){var x=0,w=A.l(y.M),v,u,t
var $async$aDp=A.h(function(f,g){if(f===1)return A.i(g,w)
for(;;)switch(x){case 0:x=3
return A.e(d.e1("DELETE","/api/v1/auth/sessions/"+e),$async$aDp)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.avx(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDp,w)},
aDo(d){var x=0,w=A.l(y.S),v,u
var $async$aDo=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e1("DELETE","/api/v1/auth/sessions"),$async$aDo)
case 3:v=u.aCf(f.h(0,"revoked"),0)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDo,w)},
aCm(d,e){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):e},
aCn(d){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):null},
aCf(d,e){var x
if(A.eL(d))return d
if(typeof d=="number")return C.c.an(d)
if(typeof d=="string"){x=A.dJ(d,null)
return x==null?e:x}return e},
aCb(d){var x
if(d==null)return null
if(d instanceof A.bd)return d
if(typeof d=="number")return new A.bd(A.hm(C.c.an(d),0,!0),0,!0).j_()
x=A.lX(A.m(d))
return x==null?null:x.j_()},
EB:function EB(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
aie:function aie(d){this.a=d},
b7F:function b7F(){},
cBF(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.aR0
break A}if("android"===w){x=L.Ah
break A}if("web"===w){x=D.aQJ
break A}x=D.aQr
break A}return x},
Mu:function Mu(d){this.a=d},
WI:function WI(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
bdu:function bdu(d){this.a=d},
bdc:function bdc(d){this.a=d},
bdd:function bdd(d,e){this.a=d
this.b=e},
bde:function bde(d,e){this.a=d
this.b=e},
bdf:function bdf(d){this.a=d},
bdh:function bdh(d,e){this.a=d
this.b=e},
bdi:function bdi(d,e){this.a=d
this.b=e},
bdg:function bdg(d){this.a=d},
bdj:function bdj(d){this.a=d},
bdk:function bdk(d){this.a=d},
bdl:function bdl(d){this.a=d},
bdm:function bdm(d){this.a=d},
bdn:function bdn(d){this.a=d},
bdo:function bdo(d){this.a=d},
bdq:function bdq(){},
bdr:function bdr(d){this.a=d},
bdt:function bdt(){},
bds:function bds(d){this.a=d},
bdp:function bdp(d,e){this.a=d
this.b=e},
yF:function yF(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h}},D,I,F,G,H,E,L
J=c[1]
A=c[0]
C=c[2]
K=c[35]
B=a.updateHolder(c[20],B)
D=c[25]
I=c[31]
F=c[10]
G=c[29]
H=c[6]
E=c[27]
L=c[38]
B.EB.prototype={}
B.aie.prototype={}
B.Mu.prototype={
W(){return new B.WI(D.bck)}}
B.WI.prototype={
a5(){this.ad()
$.ar.p1$.push(new B.bdu(this))},
jB(){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$jB=A.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.q(new B.bdc(s))
u=4
p=s.c
p.toString
x=7
return A.e(B.aDm(A.Q(p,!1,y.f).a),$async$jB)
case 7:r=e
if(s.c==null){x=1
break}s.q(new B.bdd(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.N(n)
if(p instanceof A.aB){q=p
if(s.c==null){x=1
break}s.q(new B.bde(s,q))}else{if(s.c==null){x=1
break}s.q(new B.bdf(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$jB,w)},
Bv(d){return this.be3(d)},
be3(d){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$Bv=A.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.e(F.f9(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$Bv)
case 3:if(!f||s.c==null){x=1
break}A.cB()
s.q(new B.bdh(s,d))
u=5
o=s.c
o.toString
x=8
return A.e(B.aDp(A.Q(o,!1,y.f).a,d.a),$async$Bv)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.Q(o,!1,y.D)
o=s.c
o.toString
A.af(o,!1).bd()
x=11
return A.e(q.kX(),$async$Bv)
case 11:A.t6("/login",y.z)
x=1
break
case 10:s.q(new B.bdi(s,d))
s.c.toString
A.S("\u0110\xe3 thu h\u1ed3i phi\xean \u0111\u0103ng nh\u1eadp.",!1,null)
u=2
x=7
break
case 5:u=4
k=t.pop()
o=A.N(k)
if(o instanceof A.aB){p=o
if(s.c==null){x=1
break}s.q(new B.bdj(s))
s.c.toString
A.S(p.gaI(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdk(s))
s.c.toString
A.S("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$Bv,w)},
Bw(){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Bw=A.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.f||s.r!=null){x=1
break}p=s.c
p.toString
x=3
return A.e(F.f9(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$Bw)
case 3:if(!e||s.c==null){x=1
break}A.cB()
s.q(new B.bdl(s))
u=5
p=s.c
p.toString
x=8
return A.e(B.aDo(A.Q(p,!1,y.f).a),$async$Bw)
case 8:r=e
if(s.c==null){x=1
break}s.q(new B.bdm(s))
s.c.toString
A.S("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
x=9
return A.e(s.jB(),$async$Bw)
case 9:u=2
x=7
break
case 5:u=4
n=t.pop()
p=A.N(n)
if(p instanceof A.aB){q=p
if(s.c==null){x=1
break}s.q(new B.bdn(s))
s.c.toString
A.S(q.gaI(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdo(s))
s.c.toString
A.S("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$Bw,w)},
u(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.az(q,new B.bdq(),A.am(q).j("az<1>")).gU(0)
q=A.aA(d,C.bk,y.w).w
x=y.p
w=A.a([new B.yF(D.Lq,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.bdr(d),C.m,r),C.ac],x)
if(s.e)w.push(D.Zq)
else{v=s.w
if(v!=null)w.push(new A.J(G.rf,A.O(A.a([A.o(v,r,r,r,r,r,C.vx,C.ag,r,r),C.af,H.fd(!1,48,r,"Th\u1eed l\u1ea1i",s.gFz())],x),C.j,r,C.f,C.h,0,C.n),r))
else{v=s.d.length
if(v===0)w.push(D.bs4)
else{v=A.a([new A.bA(1,C.ad,F.eQ(new B.bds(s),v,r,r,C.P,new B.bdt(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.E(v,A.a([C.af,H.fd(!0,48,D.aR1,t,u?r:s.gbe4())],x))}C.d.E(w,v)}}}return new A.dj(new A.aF(0,1/0,0,q.a.b*0.78),new A.J(D.JT,A.O(w,C.ax,r,C.f,C.w,0,C.n),r),r)}}
B.yF.prototype={
u(d){var x=this,w=null
return A.D(A.a([A.aG(x.c,x.f,w,w,19),C.bL,A.aa(A.o(x.d,w,w,w,w,w,E.jl,w,w,w),1),A.bG(w,w,w,I.Ar,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.h,0,w,w)}}
var z=a.updateTypes(["ai<~>()","K(EB)"])
B.b7F.prototype={
$2(d,e){return new A.aY(A.m(d),e,y.I)},
$S:6}
B.bdu.prototype={
$1(d){return this.a.jB()},
$S:1}
B.bdc.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bdd.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.bde.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaI()},
$S:0}
B.bdf.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.bdh.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.bdi.prototype={
$0(){var x=this.a,w=x.d,v=A.am(w).j("az<1>")
w=A.a1(new A.az(w,new B.bdg(this.b),v),v.j("X.E"))
x.d=w
x.r=null},
$S:0}
B.bdg.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.bdj.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdk.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdl.prototype={
$0(){return this.a.f=!0},
$S:0}
B.bdm.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdn.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdo.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdq.prototype={
$1(d){return!d.y},
$S:z+1}
B.bdr.prototype={
$0(){return A.af(this.a,!1).bd()},
$S:0}
B.bdt.prototype={
$2(d,e){return C.ac},
$S:23}
B.bds.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.E(16),p=s.y,o=A.Z(p?C.m.i(0.45):C.M,C.p,1),n=B.cBF(s.d)
n=A.aG(n,p?C.r:C.V,u,u,20)
x=y.p
w=A.a([new A.bA(1,C.ad,A.o(s.c,u,1,C.B,u,u,C.vy,u,u,u),u)],x)
if(p)C.d.E(w,A.a([G.a4,A.A(u,D.bUk,C.k,u,u,new A.u(C.m.i(0.16),u,u,A.E(6),u,u,C.o),u,u,u,u,E.k0,u,u,u)],x))
p=A.D(w,C.j,u,C.f,C.h,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.lM(v))
p=A.a([n,C.cB,A.aa(A.O(A.a([p,G.c8,A.o(C.d.cL(w," \xb7 "),u,1,C.B,u,u,C.bI,u,u,u)],x),C.A,u,C.f,C.h,0,C.n),1)],x)
if(r===s.a)p.push(I.Zt)
else p.push(A.bG(u,u,u,D.aSA,u,u,new B.bdp(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.A(u,A.D(p,C.j,u,C.f,C.h,0,u,u),C.k,u,u,new A.u(C.F,u,o,q,u,u,C.o),u,u,u,u,D.aJr,u,u,u)},
$S:141}
B.bdp.prototype={
$0(){return this.a.Bv(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.WI.prototype,"gFz","jB",0)
x(w,"gbe4","Bw",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a7,[B.EB,B.aie])
x(A.j7,[B.b7F,B.bdt,B.bds])
w(B.Mu,A.V)
w(B.WI,A.U)
x(A.fQ,[B.bdu,B.bdg,B.bdq])
x(A.iP,[B.bdc,B.bdd,B.bde,B.bdf,B.bdh,B.bdi,B.bdj,B.bdk,B.bdl,B.bdm,B.bdn,B.bdo,B.bdr,B.bdp])
w(B.yF,A.H)})()
A.iI(b.typeUniverse,JSON.parse('{"Mu":{"V":[],"f":[]},"WI":{"U":["Mu"]},"yF":{"H":[],"f":[]}}'))
var y=(function rtii(){var x=A.ad
return{f:x("lR"),D:x("k6"),u:x("z<EB>"),s:x("z<q>"),p:x("z<f>"),j:x("a_<@>"),I:x("aY<q,@>"),G:x("aJ<@,@>"),w:x("hc"),M:x("+current,ok(K,K)"),_:x("aie"),N:x("q"),z:x("@"),S:x("B"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.DY=new B.Mu(null)
D.p3=new A.aD(6,6)
D.J2=new A.aN(5e6)
D.J7=new A.aN(76e4)
D.Jg=new A.C(0,18,0,0)
D.Jo=new A.C(10,6,10,6)
D.aJr=new A.C(12,11,10,11)
D.rk=new A.C(14,9,14,9)
D.JM=new A.C(16,16,16,12)
D.JT=new A.C(16,8,16,16)
D.KY=new H.p7(0.22,C.a_,null)
D.aQr=new A.a9(63143,"MaterialIcons",!1)
D.Lq=new A.a9(63144,"MaterialIcons",!1)
D.aQJ=new A.a9(63551,"MaterialIcons",!1)
D.aR0=new A.a9(983167,"MaterialIcons",!1)
D.aR1=new A.a9(983172,"MaterialIcons",!1)
D.aSA=new A.a5(K.hZ,18,C.ae,null,null,null)
D.M5=new A.a5(C.iT,15,C.m,null,null,null)
D.atq=new A.b(0.0784313725490196,1,1,1,C.b)
D.b4h=x([D.atq,C.ft],A.ad("z<b>"))
D.Mz=new A.ak(C.a9,C.ai,C.l,D.b4h,null,null)
D.bck=x([],y.u)
D.aIS=new A.C(0,32,0,32)
D.Zq=new A.J(D.aIS,E.nh,null)
D.bU3=new A.W("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.fX,null,null,null,null,null,null,null,null)
D.acr=new A.dd(C.z,null,null,D.bU3,null)
D.bs4=new A.J(E.nU,D.acr,null)
D.Cz=new A.bt(null,48,null,null)
D.a4u=new A.p(!0,C.r,null,null,null,null,12,C.X,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bJy=new A.p(!0,C.r,null,null,null,null,8.5,C.X,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bUk=new A.W("HI\u1ec6N T\u1ea0I",null,D.bJy,null,null,null,null,null,null,null,null)})()};
(a=>{a["bEA7bmBQoKC6OF7QSI6R6XoGtno="]=a.current})($__dart_deferred_initializers__);