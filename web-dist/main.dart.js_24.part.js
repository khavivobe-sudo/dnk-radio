((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,K,L,B={
cYV(d){var x,w,v,u,t,s,r,q,p,o,n,m=d.h(0,"items"),l=A.a([],y.u)
if(y.j.b(m))for(x=J.aS(m),w=y.G,v=y.N,u=y.z;x.B();){t=x.gY()
if(w.b(t)){s=t.cY(0,new B.bmX(),v,u)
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
B.aMN(s.h(0,"createdAt"))
l.push(new B.Jn(r,q,p,o,B.aMN(s.h(0,"lastSeenAt")),J.n(s.h(0,"current"),!0)))}}B.aMY(d.h(0,"currentSessionId"))
return new B.aph(l)},
aO2(d){var x=0,w=A.k(y._),v,u
var $async$aO2=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.en("GET","/api/v1/auth/sessions"),$async$aO2)
case 3:v=u.cYV(f)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aO2,w)},
aO5(d,e){var x=0,w=A.k(y.M),v,u,t
var $async$aO5=A.f(function(f,g){if(f===1)return A.h(g,w)
for(;;)switch(x){case 0:x=3
return A.c(d.en("DELETE","/api/v1/auth/sessions/"+e),$async$aO5)
case 3:u=g
t=J.n(u.h(0,"ok"),!0)
v=new A.aEt(J.n(u.h(0,"current"),!0),t)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aO5,w)},
aO4(d){var x=0,w=A.k(y.S),v,u
var $async$aO4=A.f(function(e,f){if(e===1)return A.h(f,w)
for(;;)switch(x){case 0:u=B
x=3
return A.c(d.en("DELETE","/api/v1/auth/sessions"),$async$aO4)
case 3:v=u.aMQ(f.h(0,"revoked"),0)
x=1
break
case 1:return A.i(v,w)}})
return A.j($async$aO4,w)},
aMX(d,e){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):e},
aMY(d){return typeof d=="string"&&C.e.P(d).length!==0?C.e.P(d):null},
aMQ(d,e){var x
if(A.ec(d))return d
if(typeof d=="number")return C.c.ag(d)
if(typeof d=="string"){x=A.dB(d,null)
return x==null?e:x}return e},
aMN(d){var x
if(d==null)return null
if(d instanceof A.b6)return d
if(typeof d=="number")return new A.b6(A.hN(C.c.ag(d),0,!0),0,!0).jC()
x=A.mX(A.m(d))
return x==null?null:x.jC()},
Jn:function Jn(d,e,f,g,h,i){var _=this
_.a=d
_.c=e
_.d=f
_.f=g
_.x=h
_.y=i},
aph:function aph(d){this.a=d},
bmX:function bmX(){},
d0J(d){var x=d==null?"":d,w=x.toLowerCase()
A:{if("ios"===w){x=D.aXO
break A}if("android"===w){x=K.Bm
break A}if("web"===w){x=D.aXw
break A}x=D.aXe
break A}return x},
RL:function RL(d){this.a=d},
a1I:function a1I(d){var _=this
_.d=d
_.e=!0
_.f=!1
_.c=_.a=_.w=_.r=null},
bty:function bty(d){this.a=d},
btg:function btg(d){this.a=d},
bth:function bth(d,e){this.a=d
this.b=e},
bti:function bti(d,e){this.a=d
this.b=e},
btj:function btj(d){this.a=d},
btl:function btl(d,e){this.a=d
this.b=e},
btm:function btm(d,e){this.a=d
this.b=e},
btk:function btk(d){this.a=d},
btn:function btn(d){this.a=d},
bto:function bto(d){this.a=d},
btp:function btp(d){this.a=d},
btq:function btq(d){this.a=d},
btr:function btr(d){this.a=d},
bts:function bts(d){this.a=d},
btu:function btu(){},
btv:function btv(d){this.a=d},
btx:function btx(){},
btw:function btw(d){this.a=d},
btt:function btt(d,e){this.a=d
this.b=e},
Br:function Br(d,e,f,g,h){var _=this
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
B.Jn.prototype={}
B.aph.prototype={}
B.RL.prototype={
Z(){return new B.a1I(D.bjJ)}}
B.a1I.prototype={
a8(){this.af()
$.au.p1$.push(new B.bty(this))},
kl(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$kl=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:s.t(new B.btg(s))
u=4
p=s.c
p.toString
x=7
return A.c(B.aO2(A.V(p,!1,y.f).a),$async$kl)
case 7:r=e
if(s.c==null){x=1
break}s.t(new B.bth(s,r))
u=2
x=6
break
case 4:u=3
n=t.pop()
p=A.I(n)
if(p instanceof A.aE){q=p
if(s.c==null){x=1
break}s.t(new B.bti(s,q))}else{if(s.c==null){x=1
break}s.t(new B.btj(s))}x=6
break
case 3:x=2
break
case 6:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$kl,w)},
DF(d){return this.bmM(d)},
bmM(d){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$DF=A.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.r!=null||s.f){x=1
break}o=s.c
o.toString
n=d.y
m=n?"\u0110\u0103ng xu\u1ea5t thi\u1ebft b\u1ecb n\xe0y?":"Thu h\u1ed3i phi\xean?"
x=3
return A.c(F.fe(o,"H\u1ee7y","Thu h\u1ed3i",!0,n?"B\u1ea1n s\u1ebd b\u1ecb \u0111\u0103ng xu\u1ea5t kh\u1ecfi thi\u1ebft b\u1ecb hi\u1ec7n t\u1ea1i v\xe0 c\u1ea7n \u0111\u0103ng nh\u1eadp l\u1ea1i.":'Thi\u1ebft b\u1ecb "'+d.c+'" s\u1ebd kh\xf4ng th\u1ec3 ti\u1ebfp t\u1ee5c l\xe0m m\u1edbi phi\xean \u0111\u0103ng nh\u1eadp.',m),$async$DF)
case 3:if(!f||s.c==null){x=1
break}A.cJ()
s.t(new B.btl(s,d))
u=5
o=s.c
o.toString
x=8
return A.c(B.aO5(A.V(o,!1,y.f).a,d.a),$async$DF)
case 8:r=f
o=s.c
if(o==null){x=1
break}x=r.a||n?9:10
break
case 9:q=A.V(o,!1,y.D)
o=s.c
o.toString
A.ah(o,!1).be()
x=11
return A.c(q.lE(),$async$DF)
case 11:A.C4("/login",y.z)
x=1
break
case 10:s.t(new B.btm(s,d))
s.c.toString
A.W("\u0110\xe3 thu h\u1ed3i phi\xean \u0111\u0103ng nh\u1eadp.",!1,null)
u=2
x=7
break
case 5:u=4
k=t.pop()
o=A.I(k)
if(o instanceof A.aE){p=o
if(s.c==null){x=1
break}s.t(new B.btn(s))
s.c.toString
A.W(p.gaM(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.bto(s))
s.c.toString
A.W("Kh\xf4ng thu h\u1ed3i \u0111\u01b0\u1ee3c phi\xean n\xe0y.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DF,w)},
DG(){var x=0,w=A.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$DG=A.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.f||s.r!=null){x=1
break}p=s.c
p.toString
x=3
return A.c(F.fe(p,"H\u1ee7y","Thu h\u1ed3i t\u1ea5t c\u1ea3",!0,"T\u1ea5t c\u1ea3 phi\xean tr\xean c\xe1c thi\u1ebft b\u1ecb kh\xe1c s\u1ebd b\u1ecb thu h\u1ed3i ngay l\u1eadp t\u1ee9c.","\u0110\u0103ng xu\u1ea5t m\u1ecdi thi\u1ebft b\u1ecb kh\xe1c?"),$async$DG)
case 3:if(!e||s.c==null){x=1
break}A.cJ()
s.t(new B.btp(s))
u=5
p=s.c
p.toString
x=8
return A.c(B.aO4(A.V(p,!1,y.f).a),$async$DG)
case 8:r=e
if(s.c==null){x=1
break}s.t(new B.btq(s))
s.c.toString
A.W("\u0110\xe3 thu h\u1ed3i "+A.m(r)+" phi\xean \u0111\u0103ng nh\u1eadp kh\xe1c.",!1,null)
x=9
return A.c(s.kl(),$async$DG)
case 9:u=2
x=7
break
case 5:u=4
n=t.pop()
p=A.I(n)
if(p instanceof A.aE){q=p
if(s.c==null){x=1
break}s.t(new B.btr(s))
s.c.toString
A.W(q.gaM(),!0,null)}else{if(s.c==null){x=1
break}s.t(new B.bts(s))
s.c.toString
A.W("Kh\xf4ng th\u1ec3 thu h\u1ed3i c\xe1c phi\xean kh\xe1c.",!0,null)}x=7
break
case 4:x=2
break
case 7:case 1:return A.i(v,w)
case 2:return A.h(t.at(-1),w)}})
return A.j($async$DG,w)},
u(d){var x,w,v,u,t,s=this,r=null,q=s.d,p=new A.ar(q,new B.btu(),A.ai(q).i("ar<1>")).gR(0)
q=A.aF(d,C.bn,y.w).w
x=y.p
w=A.a([new B.Br(D.Ob,"Phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng",new B.btv(d),C.m,r),C.aj],x)
if(s.e)w.push(D.a1j)
else{v=s.w
if(v!=null)w.push(new A.M(G.rW,A.R(A.a([A.o(v,r,r,r,r,r,C.wi,C.ag,r,r),C.ai,H.fB(!1,48,r,"Th\u1eed l\u1ea1i",s.gI4())],x),C.j,r,C.f,C.i,0,C.n),r))
else{v=s.d.length
if(v===0)w.push(D.bzN)
else{v=A.a([new A.bJ(1,C.af,F.f8(new B.btw(s),v,r,r,C.R,new B.btx(),!0),r)],x)
if(p>0){u=s.f
t=u?"\u0110ang thu h\u1ed3i\u2026":"\u0110\u0103ng xu\u1ea5t "+p+" thi\u1ebft b\u1ecb kh\xe1c"
C.d.C(v,A.a([C.ai,H.fB(!0,48,D.aXP,t,u?r:s.gbmN())],x))}C.d.C(w,v)}}}return new A.dx(new A.aL(0,1/0,0,q.a.b*0.78),new A.M(D.MD,A.R(w,C.az,r,C.f,C.w,0,C.n),r),r)}}
B.Br.prototype={
u(d){var x=this,w=null
return A.E(A.a([A.aM(x.c,x.f,w,w,19),C.bN,A.ad(A.o(x.d,w,w,w,w,w,E.jJ,w,w,w),1),A.bO(w,w,w,I.Bx,w,w,x.e,w,w,w,w,w)],y.p),C.j,w,C.f,C.i,0,w,w)}}
var z=a.updateTypes(["a3<~>()","G(Jn)"])
B.bmX.prototype={
$2(d,e){return new A.aX(A.m(d),e,y.I)},
$S:6}
B.bty.prototype={
$1(d){return this.a.kl()},
$S:1}
B.btg.prototype={
$0(){var x=this.a
x.e=x.d.length===0
x.w=null},
$S:0}
B.bth.prototype={
$0(){var x=this.a
x.d=this.b.a
x.e=!1},
$S:0}
B.bti.prototype={
$0(){var x=this.a
x.e=!1
x.w=this.b.gaM()},
$S:0}
B.btj.prototype={
$0(){var x=this.a
x.e=!1
x.w="Kh\xf4ng t\u1ea3i \u0111\u01b0\u1ee3c danh s\xe1ch phi\xean \u0111\u0103ng nh\u1eadp."},
$S:0}
B.btl.prototype={
$0(){return this.a.r=this.b.a},
$S:0}
B.btm.prototype={
$0(){var x=this.a,w=x.d,v=A.ai(w).i("ar<1>")
w=A.X(new A.ar(w,new B.btk(this.b),v),v.i("S.E"))
x.d=w
x.r=null},
$S:0}
B.btk.prototype={
$1(d){return d.a!==this.a.a},
$S:z+1}
B.btn.prototype={
$0(){return this.a.r=null},
$S:0}
B.bto.prototype={
$0(){return this.a.r=null},
$S:0}
B.btp.prototype={
$0(){return this.a.f=!0},
$S:0}
B.btq.prototype={
$0(){return this.a.f=!1},
$S:0}
B.btr.prototype={
$0(){return this.a.f=!1},
$S:0}
B.bts.prototype={
$0(){return this.a.f=!1},
$S:0}
B.btu.prototype={
$1(d){return!d.y},
$S:z+1}
B.btv.prototype={
$0(){return A.ah(this.a,!1).be()},
$S:0}
B.btx.prototype={
$2(d,e){return C.aj},
$S:25}
B.btw.prototype={
$2(d,e){var x,w,v,u=null,t=this.a,s=t.d[e],r=t.r,q=A.F(16),p=s.y,o=A.a2(p?C.m.j(0.45):C.N,C.p,1),n=B.d0J(s.d)
n=A.aM(n,p?C.r:C.a_,u,u,20)
x=y.p
w=A.a([new A.bJ(1,C.af,A.o(s.c,u,1,C.B,u,u,C.wj,u,u,u),u)],x)
if(p)C.d.C(w,A.a([G.a5,A.B(u,D.c2h,C.k,u,u,new A.x(C.m.j(0.16),u,u,A.F(6),u,u,C.o),u,u,u,u,E.kr,u,u,u)],x))
p=A.E(w,C.j,u,C.f,C.i,0,u,u)
w=A.a([],y.s)
v=s.f
if((v==null?"":v).length!==0)w.push("IP "+A.m(v))
v=s.x
if(v!=null)w.push("Ho\u1ea1t \u0111\u1ed9ng "+F.mK(v))
p=A.a([n,C.cH,A.ad(A.R(A.a([p,G.cb,A.o(C.d.cL(w," \xb7 "),u,1,C.B,u,u,C.bP,u,u,u)],x),C.A,u,C.f,C.i,0,C.n),1)],x)
if(r===s.a)p.push(I.a1m)
else p.push(A.bO(u,u,u,D.aZl,u,u,new B.btt(t,s),u,u,u,"Thu h\u1ed3i phi\xean",u))
return A.B(u,A.E(p,C.j,u,C.f,C.i,0,u,u),C.k,u,u,new A.x(C.G,u,o,q,u,u,C.o),u,u,u,u,D.aPY,u,u,u)},
$S:169}
B.btt.prototype={
$0(){return this.a.DF(this.b)},
$S:0};(function installTearOffs(){var x=a._instance_0u
var w
x(w=B.a1I.prototype,"gI4","kl",0)
x(w,"gbmN","DG",0)})();(function inheritance(){var x=a.inheritMany,w=a.inherit
x(A.a7,[B.Jn,B.aph])
x(A.kl,[B.bmX,B.btx,B.btw])
w(B.RL,A.a1)
w(B.a1I,A.a0)
x(A.he,[B.bty,B.btk,B.btu])
x(A.jo,[B.btg,B.bth,B.bti,B.btj,B.btl,B.btm,B.btn,B.bto,B.btp,B.btq,B.btr,B.bts,B.btv,B.btt])
w(B.Br,A.J)})()
A.je(b.typeUniverse,JSON.parse('{"RL":{"a1":[],"l":[]},"a1I":{"a0":["RL"]},"Br":{"J":[],"l":[]}}'))
var y=(function rtii(){var x=A.O
return{f:x("mQ"),D:x("kV"),u:x("w<Jn>"),s:x("w<p>"),p:x("w<l>"),j:x("Y<@>"),I:x("aX<p,@>"),G:x("aK<@,@>"),w:x("hD"),M:x("+current,ok(G,G)"),_:x("aph"),N:x("p"),z:x("@"),S:x("y"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.Fr=new B.RL(null)
D.pD=new A.aH(6,6)
D.LR=new A.aR(76e4)
D.M_=new A.D(0,18,0,0)
D.M7=new A.D(10,6,10,6)
D.aPY=new A.D(12,11,10,11)
D.t_=new A.D(14,9,14,9)
D.Mv=new A.D(16,16,16,12)
D.MD=new A.D(16,8,16,16)
D.NJ=new H.qp(0.22,C.a2,null)
D.aXe=new A.ac(63143,"MaterialIcons",!1)
D.Ob=new A.ac(63144,"MaterialIcons",!1)
D.aXw=new A.ac(63551,"MaterialIcons",!1)
D.aXO=new A.ac(983167,"MaterialIcons",!1)
D.aXP=new A.ac(983172,"MaterialIcons",!1)
D.aZl=new A.a9(L.jk,18,C.ac,null,null,null)
D.OQ=new A.a9(C.ji,15,C.m,null,null,null)
D.ayw=new A.b(0.0784313725490196,1,1,1,C.b)
D.bbw=x([D.ayw,C.fL],A.O("w<b>"))
D.Pl=new A.aj(C.ab,C.ah,C.l,D.bbw,null,null)
D.bjJ=x([],y.u)
D.aPp=new A.D(0,32,0,32)
D.a1j=new A.M(D.aPp,E.nP,null)
D.c2_=new A.a_("Kh\xf4ng c\xf3 phi\xean \u0111\u0103ng nh\u1eadp \u0111ang ho\u1ea1t \u0111\u1ed9ng.",null,E.hc,null,null,null,null,null,null,null,null)
D.agx=new A.di(C.z,null,null,D.c2_,null)
D.bzN=new A.M(E.ot,D.agx,null)
D.DO=new A.bD(null,48,null,null)
D.a7D=new A.q(!0,C.r,null,null,null,null,12,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.bSr=new A.q(!0,C.r,null,null,null,null,8.5,C.a1,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
D.c2h=new A.a_("HI\u1ec6N T\u1ea0I",null,D.bSr,null,null,null,null,null,null,null,null)})()};
(a=>{a["YnzgwsZ+9PmCz14oIOZ/niYKicI="]=a.current})($__dart_deferred_initializers__);