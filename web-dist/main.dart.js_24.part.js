((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,K,L,B={
cAe(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aZ(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gY()
if(w.b(t)){s=t.cU(0,new B.b7Q(),v,u)
r=s.h(0,"id")
r=typeof r=="string"&&C.e.N(r).length!==0?C.e.N(r):""
q=s.h(0,"deviceId")
if(typeof q=="string"&&C.e.N(q).length!==0)C.e.N(q)
q=s.h(0,"deviceName")
q=typeof q=="string"&&C.e.N(q).length!==0?C.e.N(q):"Thi\u1ebft b\u1ecb"
p=s.h(0,"platform")
p=typeof p=="string"&&C.e.N(p).length!==0?C.e.N(p):null
o=s.h(0,"appVersion")
if(typeof o=="string"&&C.e.N(o).length!==0)C.e.N(o)
o=s.h(0,"ip")
o=typeof o=="string"&&C.e.N(o).length!==0?C.e.N(o):null
n=s.h(0,"userAgent")
if(typeof n=="string"&&C.e.N(n).length!==0)C.e.N(n)
B.aCj(s.h(0,"createdAt"))
l.push(new B.EA(r,q,p,o,B.aCj(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aCv(d.h(0,"currentSessionId"))
return new B.aih(l)},
aDt(d){var x=0,w=A.l(y._),v,u
var $async$aDt=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e5("GET","/api/v1/auth/sessions"),$async$aDt)
case 3:v=u.cAe(f)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDt,w)},
aDw(d,e){var x=0,w=A.l(y.M),v,u,t
var $async$aDw=A.h(function(f,g){if(f===1)return A.i(g,w)
for(;;)switch(x){case 0:x=3
return A.e(d.e5("DELETE","/api/v1/auth/sessions/"+e),$async$aDw)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.avE(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDw,w)},
aDv(d){var x=0,w=A.l(y.S),v,u
var $async$aDv=A.h(function(e,f){if(e===1)return A.i(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.e(d.e5("DELETE","/api/v1/auth/sessions"),$async$aDv)
case 3:v=u.aCn(f.h(0,"revoked"),0)
x=1
break
case 1:return A.j(v,w)}})
return A.k($async$aDv,w)},
aCu(d,e){return typeof d=="string"&&C.e.N(d).length!==0?C.e.N(d):e},
aCv(d){return typeof d=="string"&&C.e.N(d).length!==0?C.e.N(d):null},
aCn(d,e){var x
if(A.eL(d))return d
if(typeof d=="number")return C.c.an(d)
if(typeof d=="string"){x=A.dH(d,null)
return x==null?e:x}return e},
aCj(d){var x
if(d==null)return null
if(d instanceof A.ba)return d
if(typeof d=="number")return new A.ba(A.hl(C.c.an(d),0,!0),0,!0).j1()
x=A.m0(A.m(d))
return x==null?null:x.j1()},
EA:function EA(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
aih:function aih(d){this.a=d},
b7Q:function b7Q(){},
cC2(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.aSK
break A}if("android"===w){x=K.Al
break A}if("web"===w){x=D.aSs
break A}x=D.aSa
break A}return x},
Mv:function Mv(d){this.a=d},
WK:function WK(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
bdE:function bdE(d){this.a=d},
bdm:function bdm(d){this.a=d},
bdn:function bdn(d,e){this.a=d
this.b=e},
bdo:function bdo(d,e){this.a=d
this.b=e},
bdp:function bdp(d){this.a=d},
bdr:function bdr(d,e){this.a=d
this.b=e},
bds:function bds(d,e){this.a=d
this.b=e},
bdq:function bdq(d){this.a=d},
bdt:function bdt(d){this.a=d},
bdu:function bdu(d){this.a=d},
bdv:function bdv(d){this.a=d},
bdw:function bdw(d){this.a=d},
bdx:function bdx(d){this.a=d},
bdy:function bdy(d){this.a=d},
bdA:function bdA(){},
bdB:function bdB(d){this.a=d},
bdD:function bdD(){},
bdC:function bdC(d){this.a=d},
bdz:function bdz(d,e){this.a=d
this.b=e},
yD:function yD(d,e,f,g,h){var _=this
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
B.EA.prototype={}
B.aih.prototype={}
B.Mv.prototype={
X(){return new B.WK(D.bep)}}
B.WK.prototype={
a4(){this.ad()
$.ar.p1$.push(new B.bdE(this))},
jB(){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$jB=A.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.q(new B.bdm(s))
u=4
p=s.c
p.toString
x=7
return A.e(B.aDt(A.R(p,!1,y.f).a),$async$jB)
case 7:r=e
if(s.c==null){x=1
break}s.q(new B.bdn(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.O(n)
if(p instanceof A.aB){q=p
if(s.c==null){x=1
break}s.q(new B.bdo(s,q))}else{if(s.c==null){x=1
break}s.q(new B.bdp(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$jB,w)},
By(d){return this.beg(d)},
beg(d){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$By=A.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.e(F.eU(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$By)
case 3:if(!f||s.c==null){x=1
break}A.cz()
s.q(new B.bdr(s,d))
u=5
o=s.c
o.toString
x=8
return A.e(B.aDw(A.R(o,!1,y.f).a,d.a),$async$By)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.R(o,!1,y.D)
o=s.c
o.toString
A.ag(o,!1).bb()
x=11
return A.e(q.kZ(),$async$By)
case 11:A.zf("/login",y.z)
x=1
break
case 10:s.q(new B.bds(s,d))
s.c.toString
A.S("\u0110\xe3 thu h\u1ed3i phi\xean \u0111\u0103ng nh\u1eadp.",!1,null)
u=2
x=7
break
case 5:u=4
k=t.pop()
o=A.O(k)
if(o instanceof A.aB){p=o
if(s.c==null){x=1
break}s.q(new B.bdt(s))
s.c.toString
A.S(p.gaG(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdu(s))
s.c.toString
A.S("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$By,w)},
Bz(){var x=0,w=A.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Bz=A.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.f||s.r!=null){x=1
break}p=s.c
p.toString
x=3
return A.e(F.eU(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$Bz)
case 3:if(!e||s.c==null){x=1
break}A.cz()
s.q(new B.bdv(s))
u=5
p=s.c
p.toString
x=8
return A.e(B.aDv(A.R(p,!1,y.f).a),$async$Bz)
case 8:r=e
if(s.c==null){x=1
break}s.q(new B.bdw(s))
s.c.toString
A.S("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
x=9
return A.e(s.jB(),$async$Bz)
case 9:u=2
x=7
break
case 5:u=4
n=t.pop()
p=A.O(n)
if(p instanceof A.aB){q=p
if(s.c==null){x=1
break}s.q(new B.bdx(s))
s.c.toString
A.S(q.gaG(),!0,null)}else{if(s.c==null){x=1
break}s.q(new B.bdy(s))
s.c.toString
A.S("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.j(v,w)
case 2:return A.i(t.at(-1),w)}})
return A.k($async$Bz,w)},
u(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.aw(q,new B.bdA(),A.am(q).j("aw<1>")).gU(0)
q=A.aC(d,C.bl,y.w).w
x=y.p
w=A.a([new B.yD(D.LL,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.bdB(d),C.m,r),C.ah],x)
if(s.e)w.push(D.ZJ)
else{v=s.w
if(v!=null)w.push(new A.J(G.rf,A.N(A.a([A.o(v,r,r,r,r,r,C.vx,C.ae,r,r),C.ag,H.fd(!1,48,r,"Th\u1eed l\u1ea1i",s.gFE())],x),C.j,r,C.f,C.h,0,C.o),r))
else{v=s.d.length
if(v===0)w.push(D.buf)
else{v=A.a([new A.bB(1,C.ad,F.eQ(new B.bdC(s),v,r,r,C.Q,new B.bdD(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.D(v,A.a([C.ag,H.fd(!0,48,D.aSL,t,u?r:s.gbeh())],x))}C.d.D(w,v)}}}return new A.di(new A.aF(0,1/0,0,q.a.b*0.78),new A.J(D.Kd,A.N(w,C.aw,r,C.f,C.w,0,C.o),r),r)}}
B.yD.prototype={
u(d){var x=this,w=null
return A.D(A.a([A.aH(x.c,x.f,w,w,19),C.bK,A.aa(A.o(x.d,w,w,w,w,w,E.jn,w,w,w),1),A.bF(w,w,w,I.Aw,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.h,0,w,w)}}
var z=a.updateTypes(["ak<~>()","K(EA)"])
B.b7Q.prototype={
$2(d,e){return new A.aY(A.m(d),e,y.I)},
$S:6}
B.bdE.prototype={
$1(d){return this.a.jB()},
$S:1}
B.bdm.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bdn.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.bdo.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaG()},
$S:0}
B.bdp.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.bdr.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.bds.prototype={
$0(){var x=this.a,w=x.d,v=A.am(w).j("aw<1>")
w=A.a1(new A.aw(w,new B.bdq(this.b),v),v.j("V.E"))
x.d=w
x.r=null},
$S:0}
B.bdq.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.bdt.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdu.prototype={
$0(){return this.a.r=null},
$S:0}
B.bdv.prototype={
$0(){return this.a.f=!0},
$S:0}
B.bdw.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdx.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdy.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bdA.prototype={
$1(d){return!d.y},
$S:z+1}
B.bdB.prototype={
$0(){return A.ag(this.a,!1).bb()},
$S:0}
B.bdD.prototype={
$2(d,e){return C.ah},
$S:23}
B.bdC.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.E(16),p=s.y,o=A.Z(p?C.m.i(0.45):C.M,C.p,1),n=B.cC2(s.d)
n=A.aH(n,p?C.r:C.Z,u,u,20)
x=y.p
w=A.a([new A.bB(1,C.ad,A.o(s.c,u,1,C.B,u,u,C.vy,u,u,u),u)],x)
if(p)C.d.D(w,A.a([G.a4,A.y(u,D.bWc,C.k,u,u,new A.u(C.m.i(0.16),u,u,A.E(6),u,u,C.n),u,u,u,u,E.k3,u,u,u)],x))
p=A.D(w,C.j,u,C.f,C.h,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.lP(v))
p=A.a([n,C.cC,A.aa(A.N(A.a([p,G.c9,A.o(C.d.cM(w," \xb7 "),u,1,C.B,u,u,C.bM,u,u,u)],x),C.A,u,C.f,C.h,0,C.o),1)],x)
if(r===s.a)p.push(I.ZM)
else p.push(A.bF(u,u,u,D.aUh,u,u,new B.bdz(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.y(u,A.D(p,C.j,u,C.f,C.h,0,u,u),C.k,u,u,new A.u(C.F,u,o,q,u,u,C.n),u,u,u,u,D.aL6,u,u,u)},
$S:186}
B.bdz.prototype={
$0(){return this.a.By(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.WK.prototype,"gFE","jB",0)
x(w,"gbeh","Bz",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a7,[B.EA,B.aih])
x(A.jB,[B.b7Q,B.bdD,B.bdC])
w(B.Mv,A.Y)
w(B.WK,A.W)
x(A.fR,[B.bdE,B.bdq,B.bdA])
x(A.iP,[B.bdm,B.bdn,B.bdo,B.bdp,B.bdr,B.bds,B.bdt,B.bdu,B.bdv,B.bdw,B.bdx,B.bdy,B.bdB,B.bdz])
w(B.yD,A.H)})()
A.iH(b.typeUniverse,JSON.parse('{"Mv":{"Y":[],"f":[]},"WK":{"W":["Mv"]},"yD":{"H":[],"f":[]}}'))
var y=(function rtii(){var x=A.ae
return{f:x("lV"),D:x("k6"),u:x("A<EA>"),s:x("A<q>"),p:x("A<f>"),j:x("a_<@>"),I:x("aY<q,@>"),G:x("aL<@,@>"),w:x("hc"),M:x("+current,ok(K,K)"),_:x("aih"),N:x("q"),z:x("@"),S:x("B"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.E2=new B.Mv(null)
D.p2=new A.aE(6,6)
D.Jr=new A.aN(76e4)
D.JA=new A.C(0,18,0,0)
D.JI=new A.C(10,6,10,6)
D.aL6=new A.C(12,11,10,11)
D.rk=new A.C(14,9,14,9)
D.K5=new A.C(16,16,16,12)
D.Kd=new A.C(16,8,16,16)
D.Li=new H.p6(0.22,C.a1,null)
D.aSa=new A.a9(63143,"MaterialIcons",!1)
D.LL=new A.a9(63144,"MaterialIcons",!1)
D.aSs=new A.a9(63551,"MaterialIcons",!1)
D.aSK=new A.a9(983167,"MaterialIcons",!1)
D.aSL=new A.a9(983172,"MaterialIcons",!1)
D.aUh=new A.a4(L.iY,18,C.aa,null,null,null)
D.Mp=new A.a4(C.iW,15,C.m,null,null,null)
D.auo=new A.b(0.0784313725490196,1,1,1,C.b)
D.b6m=x([D.auo,C.fx],A.ae("A<b>"))
D.MT=new A.ah(C.a9,C.af,C.l,D.b6m,null,null)
D.bep=x([],y.u)
D.aKy=new A.C(0,32,0,32)
D.ZJ=new A.J(D.aKy,E.nj,null)
D.bVV=new A.X("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.fX,null,null,null,null,null,null,null,null)
D.acI=new A.d7(C.z,null,null,D.bVV,null)
D.buf=new A.J(E.nW,D.acI,null)
D.CB=new A.bu(null,48,null,null)
D.a4H=new A.p(!0,C.r,null,null,null,null,12,C.a0,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bLm=new A.p(!0,C.r,null,null,null,null,8.5,C.a0,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bWc=new A.X("HI\u1ec6N T\u1ea0I",null,D.bLm,null,null,null,null,null,null,null,null)})()};
(a=>{a["lX3iNmjN3buem+jd1IadKAJJKzE="]=a.current})($__dart_deferred_initializers__);