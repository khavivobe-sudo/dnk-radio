((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,B={
czH(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aZ(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gY()
if(w.b(t)){s=t.cP(0,new B.b7E(),v,u)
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
B.aC9(s.h(0,"createdAt"))
l.push(new B.EL(r,q,p,o,B.aC9(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aCl(d.h(0,"currentSessionId"))
return new B.aic(l)},
aDk(d){var x=0,w=A.l(y._),v,u
var $async$aDk=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e1("GET","/api/v1/auth/sessions"),$async$aDk)
case 3:v=u.czH(f)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDk,w)},
aDn(d,e){var x=0,w=A.l(y.M),v,u,t
var $async$aDn=A.h(function(f,g){if(f===1)return A.i(g,w)
for(;;)switch(x){case 0:x=3
return A.e(d.e1("DELETE","/api/v1/auth/sessions/"+e),$async$aDn)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.avv(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDn,w)},
aDm(d){var x=0,w=A.l(y.S),v,u
var $async$aDm=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e1("DELETE","/api/v1/auth/sessions"),$async$aDm)
case 3:v=u.aCd(f.h(0,"revoked"),0)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDm,w)},
aCk(d,e){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):e},
aCl(d){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):null},
aCd(d,e){var x
if(A.eL(d))return d
if(typeof d=="number")return C.c.an(d)
if(typeof d=="string"){x=A.dJ(d,null)
return x==null?e:x}return e},
aC9(d){var x
if(d==null)return null
if(d instanceof A.bd)return d
if(typeof d=="number")return new A.bd(A.ho(C.c.an(d),0,!0),0,!0).j_()
x=A.lX(A.m(d))
return x==null?null:x.j_()},
EL:function EL(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
aic:function aic(d){this.a=d},
b7E:function b7E(){},
cBt(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.aR_
break A}if("android"===w){x=K.Ah
break A}if("web"===w){x=D.aQI
break A}x=D.aQq
break A}return x},
MF:function MF(d){this.a=d},
WG:function WG(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
bdt:function bdt(d){this.a=d},
bdb:function bdb(d){this.a=d},
bdc:function bdc(d,e){this.a=d
this.b=e},
bdd:function bdd(d,e){this.a=d
this.b=e},
bde:function bde(d){this.a=d},
bdg:function bdg(d,e){this.a=d
this.b=e},
bdh:function bdh(d,e){this.a=d
this.b=e},
bdf:function bdf(d){this.a=d},
bdi:function bdi(d){this.a=d},
bdj:function bdj(d){this.a=d},
bdk:function bdk(d){this.a=d},
bdl:function bdl(d){this.a=d},
bdm:function bdm(d){this.a=d},
bdn:function bdn(d){this.a=d},
bdp:function bdp(){},
bdq:function bdq(d){this.a=d},
bds:function bds(){},
bdr:function bdr(d){this.a=d},
bdo:function bdo(d,e){this.a=d
this.b=e},
yQ:function yQ(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h}},D,K,L,F,G,H,E,I
J=c[1]
A=c[0]
C=c[2]
B=a.updateHolder(c[32],B)
D=c[63]
K=c[74]
L=c[46]
F=c[11]
G=c[40]
H=c[7]
E=c[39]
I=c[66]
B.EL.prototype={}
B.aic.prototype={}
B.MF.prototype={
W(){return new B.WG(D.bcj)}}
B.WG.prototype={
a5(){this.ad()
$.at.p1$.push(new B.bdt(this))},
jB(){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$jB=A.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.q(new B.bdb(s))
u=4
p=s.c
p.toString
x=7
return A.e(B.aDk(A.R(p,!1,y.f).a),$async$jB)
case 7:r=e
if(s.c==null){x=1
break}s.q(new B.bdc(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.N(n)
if(p instanceof A.aB){q=p
if(s.c==null){x=1
break}s.q(new B.bdd(s,q))}else{if(s.c==null){x=1
break}s.q(new B.bde(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$jB,w)},
Bv(d){return this.be1(d)},
be1(d){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$Bv=A.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.e(F.fb(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$Bv)
case 3:if(!f||s.c==null){x=1
break}A.cB()
s.q(new B.bdg(s,d))
u=5
o=s.c
o.toString
x=8
return A.e(B.aDn(A.R(o,!1,y.f).a,d.a),$async$Bv)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.R(o,!1,y.D)
o=s.c
o.toString
A.af(o,!1).bd()
x=11
return A.e(q.kX(),$async$Bv)
case 11:A.t2("/login",y.z)
x=1
break
case 10:s.q(new B.bdh(s,d))
s.c.toString
A.T("\u0110\xe3 thu h\u1ed3i phi\xean \u0111\u0103ng nh\u1eadp.",!1,null)
u=2
x=7
break
case 5:u=4
k=t.pop()
o=A.N(k)
if(o instanceof A.aB){p=o
if(s.c==null){x=1
break}s.q(new B.bdi(s))
s.c.toString
A.T(p.gaI(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdj(s))
s.c.toString
A.T("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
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
return A.e(F.fb(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$Bw)
case 3:if(!e||s.c==null){x=1
break}A.cB()
s.q(new B.bdk(s))
u=5
p=s.c
p.toString
x=8
return A.e(B.aDm(A.R(p,!1,y.f).a),$async$Bw)
case 8:r=e
if(s.c==null){x=1
break}s.q(new B.bdl(s))
s.c.toString
A.T("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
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
break}s.q(new B.bdm(s))
s.c.toString
A.T(q.gaI(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdn(s))
s.c.toString
A.T("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$Bw,w)},
u(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.az(q,new B.bdp(),A.am(q).j("az<1>")).gU(0)
q=A.aA(d,C.bk,y.w).w
x=y.p
w=A.a([new B.yQ(D.Lp,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.bdq(d),C.m,r),C.ad],x)
if(s.e)w.push(D.Zp)
else{v=s.w
if(v!=null)w.push(new A.J(G.rf,A.O(A.a([A.o(v,r,r,r,r,r,C.vx,C.ag,r,r),C.af,H.ff(!1,48,r,"Th\u1eed l\u1ea1i",s.gFz())],x),C.j,r,C.f,C.h,0,C.n),r))
else{v=s.d.length
if(v===0)w.push(D.bs3)
else{v=A.a([new A.bA(1,C.ac,F.eR(new B.bdr(s),v,r,r,C.P,new B.bds(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.E(v,A.a([C.af,H.ff(!0,48,D.aR0,t,u?r:s.gbe2())],x))}C.d.E(w,v)}}}return new A.dj(new A.aF(0,1/0,0,q.a.b*0.78),new A.J(D.JS,A.O(w,C.ax,r,C.f,C.w,0,C.n),r),r)}}
B.yQ.prototype={
u(d){var x=this,w=null
return A.D(A.a([A.aG(x.c,x.f,w,w,19),C.bL,A.ab(A.o(x.d,w,w,w,w,w,E.jl,w,w,w),1),A.bG(w,w,w,I.Ar,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.h,0,w,w)}}
var z=a.updateTypes(["ah<~>()","K(EL)"])
B.b7E.prototype={
$2(d,e){return new A.aY(A.m(d),e,y.I)},
$S:6}
B.bdt.prototype={
$1(d){return this.a.jB()},
$S:1}
B.bdb.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bdc.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.bdd.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaI()},
$S:0}
B.bde.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.bdg.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.bdh.prototype={
$0(){var x=this.a,w=x.d,v=A.am(w).j("az<1>")
w=A.a1(new A.az(w,new B.bdf(this.b),v),v.j("X.E"))
x.d=w
x.r=null},
$S:0}
B.bdf.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.bdi.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdj.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdk.prototype={
$0(){return this.a.f=!0},
$S:0}
B.bdl.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdm.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdn.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdp.prototype={
$1(d){return!d.y},
$S:z+1}
B.bdq.prototype={
$0(){return A.af(this.a,!1).bd()},
$S:0}
B.bds.prototype={
$2(d,e){return C.ad},
$S:22}
B.bdr.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.E(16),p=s.y,o=A.Z(p?C.m.i(0.45):C.M,C.p,1),n=B.cBt(s.d)
n=A.aG(n,p?C.r:C.V,u,u,20)
x=y.p
w=A.a([new A.bA(1,C.ac,A.o(s.c,u,1,C.B,u,u,C.vy,u,u,u),u)],x)
if(p)C.d.E(w,A.a([G.a4,A.A(u,D.bUk,C.k,u,u,new A.u(C.m.i(0.16),u,u,A.E(6),u,u,C.o),u,u,u,u,E.k0,u,u,u)],x))
p=A.D(w,C.j,u,C.f,C.h,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.lO(v))
p=A.a([n,C.cB,A.ab(A.O(A.a([p,G.c8,A.o(C.d.cL(w," \xb7 "),u,1,C.B,u,u,C.bI,u,u,u)],x),C.A,u,C.f,C.h,0,C.n),1)],x)
if(r===s.a)p.push(I.Zs)
else p.push(A.bG(u,u,u,D.aSz,u,u,new B.bdo(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.A(u,A.D(p,C.j,u,C.f,C.h,0,u,u),C.k,u,u,new A.u(C.F,u,o,q,u,u,C.o),u,u,u,u,D.aJp,u,u,u)},
$S:149}
B.bdo.prototype={
$0(){return this.a.Bv(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.WG.prototype,"gFz","jB",0)
x(w,"gbe2","Bw",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a7,[B.EL,B.aic])
x(A.i9,[B.b7E,B.bds,B.bdr])
w(B.MF,A.Q)
w(B.WG,A.V)
x(A.eO,[B.bdt,B.bdf,B.bdp])
x(A.hl,[B.bdb,B.bdc,B.bdd,B.bde,B.bdg,B.bdh,B.bdi,B.bdj,B.bdk,B.bdl,B.bdm,B.bdn,B.bdq,B.bdo])
w(B.yQ,A.H)})()
A.fG(b.typeUniverse,JSON.parse('{"MF":{"Q":[],"f":[]},"WG":{"V":["MF"]},"yQ":{"H":[],"f":[]}}'))
var y=(function rtii(){var x=A.a8
return{f:x("k7"),D:x("iR"),u:x("x<EL>"),s:x("x<p>"),p:x("x<f>"),j:x("a_<@>"),I:x("aY<p,@>"),G:x("aJ<@,@>"),w:x("fT"),M:x("+current,ok(K,K)"),_:x("aic"),N:x("p"),z:x("@"),S:x("B"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.DY=new B.MF(null)
D.aJp=new A.C(12,11,10,11)
D.JS=new A.C(16,8,16,16)
D.aQq=new A.aa(63143,"MaterialIcons",!1)
D.Lp=new A.aa(63144,"MaterialIcons",!1)
D.aQI=new A.aa(63551,"MaterialIcons",!1)
D.aR_=new A.aa(983167,"MaterialIcons",!1)
D.aR0=new A.aa(983172,"MaterialIcons",!1)
D.aSz=new A.a5(L.hZ,18,C.ae,null,null,null)
D.bcj=x([],y.u)
D.aIQ=new A.C(0,32,0,32)
D.Zp=new A.J(D.aIQ,E.nh,null)
D.bU3=new A.W("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.fY,null,null,null,null,null,null,null,null)
D.acp=new A.dd(C.z,null,null,D.bU3,null)
D.bs3=new A.J(E.nU,D.acp,null)
D.a4t=new A.q(!0,C.r,null,null,null,null,12,C.X,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bJx=new A.q(!0,C.r,null,null,null,null,8.5,C.X,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bUk=new A.W("HI\u1ec6N T\u1ea0I",null,D.bJx,null,null,null,null,null,null,null,null)})()};
(a=>{a["q/tbriIlAhXa9s8uKxpzyI+npj0="]=a.current})($__dart_deferred_initializers__);