((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,D={
b6q(d){var x,w,v,u
if(d==null||d.length===0)return null
x=C.e.O(d.toLowerCase())
w=B.bBJ.h(0,x)
if(w==null)w=x
for(v=0;v<10;++v){u=B.pu[v]
if(u.a===w)return u}for(v=0;v<10;++v){u=B.pu[v]
if(u.b.toLowerCase()===x)return u}return null},
Me(d){var x,w=D.b6q(d)
if(w!=null)return w.b
x=C.e.O(d==null?"":d)
return x.length===0?"T\u1ef1 do":x},
d2_(d){return D.ctM(d)},
ctM(d){var x,w,v,u,t,s,r,q,p,o,n=null,m=d.h(0,"scheduledAt")
if(m==null)m=d.h(0,"startAt")
x=D.aO8(m==null?d.h(0,"scheduled_at"):m)
if(x==null){m=d.h(0,"startsAtMs")
w=D.cvB(m==null?d.h(0,"scheduledAtMs"):m)
if(w!=null)x=new A.b9(A.i4(w,0,!1),0,!1)}m=d.h(0,"id")
if(m==null)m=d.h(0,"scheduleId")
if(!(typeof m=="string"))m=m==null?"":A.m(m)
v=d.h(0,"title")
if(!(typeof v=="string"))v=v==null?"Ph\xf2ng Live":A.m(v)
u=x==null?new A.b9(Date.now(),0,!1).kM(36e8):x
t=d.h(0,"topic")
if(t==null)t=n
else t=typeof t=="string"?t:A.m(t)
s=d.h(0,"category")
if(s==null)s=d.h(0,"categoryCode")
if(s==null)s=n
else s=typeof s=="string"?s:A.m(s)
r=d.h(0,"coverUrl")
if(r==null)r=n
else r=typeof r=="string"?r:A.m(r)
q=d.h(0,"dj")
q=A.ie(q==null?d.h(0,"host"):q)
p=d.h(0,"status")
if(!(typeof p=="string"))p=p==null?"scheduled":A.m(p)
o=d.h(0,"roomId")
if(o==null)o=n
else o=typeof o=="string"?o:A.m(o)
return new D.h6(m,v,u,t,s,r,q,p,o,D.uH(d.h(0,"maxListeners"),100),D.cvm(d.h(0,"subscribedByMe")),D.uH(d.h(0,"subscriberCount"),0),D.aO8(d.h(0,"createdAt")))},
uH(d,e){var x
if(A.ec(d))return d
if(typeof d=="number")return C.c.ah(d)
if(typeof d=="string"){x=A.dL(d,null)
return x==null?e:x}return e},
cvB(d){if(d==null)return null
if(A.ec(d))return d
if(typeof d=="number")return C.c.ah(d)
if(typeof d=="string")return A.dL(d,null)
return null},
cvm(d){if(A.fX(d))return d
if(typeof d=="number")return d!==0
if(typeof d=="string")return d==="true"||d==="1"
return!1},
aO8(d){var x
if(d==null)return null
if(d instanceof A.b9)return d.jE()
if(typeof d=="number")return new A.b9(A.i4(C.c.ah(d),0,!1),0,!1).jE()
x=A.n4(A.m(d))
return x==null?null:x.jE()},
mm:function mm(d,e){this.a=d
this.b=e},
h6:function h6(d,e,f,g,h,i,j,k,l,m,n,o,p){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=i
_.r=j
_.w=k
_.x=l
_.y=m
_.z=n
_.Q=o
_.as=p},
ZE:function ZE(d,e){this.c=d
this.a=e},
b2K(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h=null,g=d.h(0,"kind"),f=J.cj(g==null?"admin_broadcast":g)
g=d.h(0,"style")
x=J.cj(g==null?"":g)
A:{if("royal_crimson"===x){g=B.bHH
break A}if("celestial_sakura"===x){g=B.w5
break A}g=f==="vip_gift"?B.w5:B.bHG
break A}w=A.bY(d.h(0,"remainingMs"))
v=w==null?h:C.c.ah(w)
w=A.bY(d.h(0,"durationMs"))
u=w==null?h:C.c.ah(w)
if(u==null)u=15e3
t=C.h.u(v==null?u:v,3500,3e4)
w=d.h(0,"senderName")
s=C.e.O(J.cj(w==null?"":w))
w=d.h(0,"receiverName")
r=C.e.O(J.cj(w==null?"":w))
w=d.h(0,"roomTitle")
q=C.e.O(J.cj(w==null?"":w))
w=d.h(0,"giftName")
p=C.e.O(J.cj(w==null?"":w))
w=d.h(0,"message")
if(w==null)w=d.h(0,"text")
o=C.e.O(J.cj(w==null?"":w))
w=f==="vip_gift"
if(w){n=q.length!==0?" t\u1ea1i ph\xf2ng \u300c"+q+"\u300d":""
m="\ud83c\udf20 "+s+" v\u1eeba t\u1eb7ng qu\xe0 VIP "+p+" \u0111\u1ebfn "+r+n+"!"}else m=o
n=d.h(0,"id")
n=J.cj(n==null?""+1000*Date.now():n)
l=o.length!==0?o:m
if(w)w="QU\xc0 VIP \u0110\u1ed8C QUY\u1ec0N"
else w=s.length!==0?"TH\xd4NG B\xc1O \xb7 "+s:"TH\xd4NG B\xc1O TO\xc0N PH\xd2NG"
k=A.bY(d.h(0,"senderVipTier"))
if(k!=null)C.c.ah(k)
k=d.h(0,"roomId")
k=k==null?h:J.cj(k)
j=q.length!==0?q:h
i=d.h(0,"giftEmoji")
if(i!=null)J.cj(i)
return new D.lM(n,f,l,w,k,j,t,g,h)},
c0Y(d,e,f,g){var x=d.a
J.aA(x.save())
x.translate(e.a,e.b)
d.aL(f)
d.S($.cyl(),g)
x.restore()},
MW:function MW(d,e){this.a=d
this.b=e},
lM:function lM(d,e,f,g,h,i,j,k,l){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.w=h
_.x=i
_.Q=j
_.as=k
_.at=l},
FY:function FY(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h},
aE5:function aE5(d,e){var _=this
_.d=$
_.bs$=d
_.a1$=e
_.c=_.a=null},
c10:function c10(d){this.a=d},
c1_:function c1_(d,e,f,g,h){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h},
c0Z:function c0Z(d,e){this.a=d
this.b=e},
avF:function avF(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
Pl:function Pl(d,e,f,g,h,i,j,k,l,m,n,o){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=i
_.r=j
_.w=k
_.x=l
_.y=m
_.z=n
_.Q=o},
aE4:function aE4(d,e,f,g,h){var _=this
_.b=d
_.c=e
_.d=f
_.e=g
_.a=h},
abd:function abd(){}},B,E,G,I,H,F
J=c[1]
A=c[0]
C=c[2]
D=a.updateHolder(c[17],D)
B=c[52]
E=c[51]
G=c[38]
I=c[53]
H=c[30]
F=c[28]
D.mm.prototype={}
D.h6.prototype={
gbya(){var x=this.e
return D.Me(x==null?this.d:x)}}
D.ZE.prototype={
v(d){var x,w=null,v=this.c,u=v?7:10,t=v?3:5,s=C.H.i(0.86),r=A.F(999),q=A.W(C.n.i(0.4),C.o,1),p=v?9:11
p=A.aC(F.HO,v?9:11,p)
x=A.aC(w,w,v?5:7)
return A.A(w,A.E(A.a([p,x,A.o("\u0110ang k\u1ebft n\u1ed1i l\u1ea1i",w,w,w,w,w,A.ak(w,w,C.r,w,w,w,w,w,"BeVietnamPro",w,w,v?9.5:11,w,w,C.a_,w,1.1,!0,w,w,w,w,w,w,w,w),w,w,w)],y.e),C.j,w,C.f,C.w,0,w,w),C.k,w,w,new A.u(s,w,q,r,w,w,C.m),w,w,w,w,new A.D(u,t,u,t),w,w,w)}}
D.MW.prototype={
R(){return"PetalBannerTheme."+this.b}}
D.lM.prototype={}
D.FY.prototype={
Z(){return new D.aE5(null,null)}}
D.aE5.prototype={
a9(){var x,w,v=this
v.ae()
x=A.bp(null,A.cJ(0,0,C.h.u(v.a.c.Q,2500,35e3),0),null,1,null,v)
x.dh()
w=x.cs$
w.b=!0
w.a.push(new D.c10(v))
v.d=x
x.h8(0)},
aP(d){var x,w,v=this
v.b4(d)
x=v.a.c
if(d.c.a!==x.a){w=v.d
w===$&&A.e()
w.e=A.cJ(0,0,C.h.u(x.Q,2500,35e3),0)
v.d.h8(0)}},
l(){var x=this.d
x===$&&A.e()
x.l()
this.aSF()},
bjZ(d){var x,w,v
switch(d.as.a){case 2:return B.cky
case 1:return B.ckA
case 3:x=d.at
if(x==null)x=B.aJ_
w=A.ad(B.alL,x,0.24)
w.toString
v=A.ad(B.ajT,x,0.35)
v.toString
return new D.Pl(B.J0,w,B.J0,x,E.Ku,B.I4,x,B.al5,v,B.t_,I.Iy,x)
case 0:return B.ckz}},
v(d){var x,w,v=this,u=v.a.c,t=v.bjZ(u)
if(u.b==="vip_gift"){x=u.w
x=x!=null&&x.length!==0}else x=!1
if(x){x=v.a
w=x.e!=null&&u.w!=x.f}else w=!1
x=v.d
x===$&&A.e()
return new A.c7(A.cc(x,new D.c1_(v,u.Q/1000,w,u,t),new D.avF(u,t,w,null)),null)}}
D.avF.prototype={
v(d){var x,w,v,u,t,s,r,q,p,o,n,m,l=null,k="BeVietnamPro",j=this.c,i=j.b
if(i==="vip_gift")x=C.bR
else x=i==="vip_entrance"?H.hP:B.b1J
i=A.F(14)
w=this.d
v=y.c
u=A.a([w.a,w.b,w.c],v)
t=w.d
s=A.W(t.i(0.92),C.o,1.4)
r=w.e
q=A.a([new A.aJ(0,C.J,r.i(0.34),C.ev,16),B.afa],y.b)
p=A.a([t,r],v)
o=A.W(C.x.i(0.65),C.o,1)
p=A.A(l,A.bz(A.aE(x,B.aL5,l,l,18),l,l,l),C.k,l,l,new A.u(l,l,o,l,l,new A.ae(C.a7,C.ae,C.l,p,l,l),C.Y),l,34,l,l,l,l,l,34)
o=A.F(999)
n=y.e
o=A.a([A.A(l,A.o(j.d,l,l,l,l,l,A.ak(l,l,w.w,l,l,l,l,l,k,l,l,8.5,l,l,C.cn,l,1.1,!0,l,0.35,l,l,l,l,l,l),l,l,l),C.k,l,l,new A.u(w.r,l,l,o,l,l,C.m),l,l,l,l,B.aYs,l,l,l)],n)
m=j.x
if(m!=null&&m.length!==0)C.d.C(o,A.a([C.aZ,new A.bL(1,C.ak,A.o("Ph\xf2ng: "+m,l,1,C.A,l,l,A.ak(l,l,t,l,l,l,l,l,k,l,l,10.2,l,l,C.C,l,l,!0,l,l,l,l,l,l,l,l),l,l,l),l)],n))
j=A.a([p,C.aX,A.ac(A.U(A.a([A.E(o,C.j,l,C.f,C.i,0,l,l),H.ca,A.o(j.c,l,2,C.A,l,l,A.ak(l,l,w.f,l,l,l,l,l,k,l,l,12.2,l,l,C.C,l,1.28,!0,l,l,l,l,l,A.a([new A.dr(r.i(0.65),C.t,8),B.bTf],y.l),l,l),l,l,l)],n),C.B,l,C.f,C.w,0,C.p),1)],n)
if(this.e)C.d.C(j,A.a([C.M,A.A(l,B.cax,C.k,l,l,new A.u(l,l,l,A.F(999),l,new A.ae(C.aj,C.ax,C.l,A.a([t,r],v),l,l),C.m),l,l,l,l,G.AU,l,l,l)],n))
return A.A(l,A.E(j,C.j,l,C.f,C.i,0,l,l),C.k,l,B.aei,new A.u(l,l,s,i,q,new A.ae(C.aj,C.ax,C.l,u,l,l),C.m),l,l,l,l,B.aVg,l,l,1/0)}}
D.Pl.prototype={}
D.aE4.prototype={
au(a7,a8){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,a0,a1,a2,a3,a4,a5=a8.a,a6=a8.b
if(a5<=4||a6<=4)return
x=this.b
w=-a5*0.25+a5*1.5*C.c.I(x*0.42,1)
v=$.cQF()
u=this.d
t=u.d
s=y.c
v.sN(A.cf(new A.d(w-58,0),new A.d(w+58,0),A.a([t.i(0),C.x.i(0.85),t.i(0)],s),C.d2,C.l,null))
r=a5-14
a7.aQ(new A.d(14,0.8),new A.d(r,0.8),v)
q=a6-0.8
a7.aQ(new A.d(14,q),new A.d(r,q),v)
v=$.cQD()
v.r=t.i(0.85).gk()
D.c0Y(a7,B.bE6,3.2,v)
q=a5-8
D.c0Y(a7,new A.d(q,8),3.2,v)
r=a6-8
D.c0Y(a7,new A.d(8,r),3.2,v)
D.c0Y(a7,new A.d(q,r),3.2,v)
p=12+(a5-24)*C.c.u(1-this.c,0,1)
if(p>13){v=$.cQC()
v.sN(A.cf(new A.d(12,a6),new A.d(p,a6),A.a([u.e,C.x,t],s),C.d2,C.l,null))
s=a6-1.6
a7.aQ(new A.d(12,s),new A.d(p,s),v)}for(v=a7.a,o=u.y,t=x*1.4,s=a6+18,n=u.x,m=0;m<18;++m){l=Math.sin((m+11)*12.9898+78.233)*43758.5453
r=Math.floor(l)
k=Math.sin((m+37)*12.9898+78.233)*43758.5453
j=C.c.I(x*(0.24+0.14*(l-r))+(k-Math.floor(k)),1)
if(j<0.14)r=j/0.14
else r=j>0.74?(1-j)/0.26:1
i=C.c.u(r,0,1)
if(i<=0.02)continue
l=Math.sin((m+53)*12.9898+78.233)*43758.5453
r=Math.floor(l)
q=Math.sin(j*5.2+t+m)
k=Math.sin((m+71)*12.9898+78.233)*43758.5453
h=Math.sin(x*(2.6+(k-Math.floor(k)))+m*1.7)
g=(m&1)===0?n:o
f=$.cQG()
f.r=g.i(0.84*i).gk()
J.aA(v.save())
v.translate(a5*(0.04+0.92*(l-r))+q*10.5,-5+j*s)
l=Math.sin((m+89)*12.9898+78.233)*43758.5453
v.rotate((x*(0.9+0.8*(l-Math.floor(l)))+m)*180/3.141592653589793,0,0)
v.scale(3.1*(0.36+0.64*Math.abs(h)),4.6)
r=$.cQH()
e=f.E()
q=r.e
v.drawPath((q==null?r.e=new A.bb(r.gaS().a.snapshot()):q).a,e)
e.delete()
v.restore()}for(t=u.Q,s=a5*0.16,r=a5-20,q=a6*0.62+15,h=x*8.4,u=u.z,m=0;m<36;++m){l=Math.sin((m+113)*12.9898+78.233)*43758.5453
f=Math.floor(l)
k=Math.sin((m+149)*12.9898+78.233)*43758.5453
j=C.c.I(x*(0.4+0.26*(l-f))+(k-Math.floor(k)),1)
i=C.c.u(j<0.16?j/0.16:(1-j)/0.84,0,1)
if(i<=0.02)continue
d=Math.min(52,s)
a0=Math.max(d+24,r)
l=Math.sin((m+173)*12.9898+78.233)*43758.5453
a1=d+(a0-d)*(l-Math.floor(l))+Math.sin(j*6.5+m*1.3)*5.5
l=Math.sin((m+197)*12.9898+78.233)*43758.5453
a2=a6*(0.44+0.14*(l-Math.floor(l)))+j*q
a3=0.45+0.55*Math.sin(h+m*2.3)
if(C.h.I(m,3)===0)o=C.x
else o=(m&1)===0?u:t
f=$.cQE()
f.r=o.i(C.c.u(i*a3*0.94,0,1)).gk()
if(C.h.I(m,4)===0){a4=2.1+1.8*a3
J.aA(v.save())
v.translate(a1,a2)
v.scale(a4,a4)
a4=$.cyl()
e=f.E()
f=a4.e
v.drawPath((f==null?a4.e=new A.bb(a4.gaS().a.snapshot()):f).a,e)
e.delete()
v.restore()}else{e=f.E()
v.drawCircle(a1,a2,0.9+1.1*a3,e)
e.delete()}}},
bI(d){return d.b!==this.b||d.c!==this.c}}
D.abd.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc0())
x.a1$=null
x.a4()},
b6(){this.bg()
this.be()
this.c1()}}
var z=a.updateTypes(["h6(aO<p,@>)"])
D.c10.prototype={
$1(d){if(d===C.bg)this.a.a.d.$0()},
$S:16}
D.c1_.prototype={
$2(d,e){var x,w,v,u,t,s,r,q,p=this,o=null,n=p.a,m=n.d
m===$&&A.e()
m=m.x
m===$&&A.e()
x=p.b
w=m*x
v=C.c.u(w/0.55,0,1)
u=C.c.u((x-w)/0.55,0,1)
x=C.aS.aa(v)
t=E.tj.aa(u)
s=C.c.u(Math.min(v,u),0,1)
r=p.c
q=r?new D.c0Z(n,p.d):o
n.a.toString
return A.csr(A.fA(A.cN(A.aR(C.eL,new A.L(C.oO,A.bR(e,new D.aE4(w,m,p.e,!0,o),!1,o,o,C.a2,!1),o),C.v,!1,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,q,o,o,o,o,o,o,!1,C.I),!r,o),s),!0,new A.d((1-x)*0.22-(1-t)*0.16,0))},
$S:913}
D.c0Z.prototype={
$0(){var x,w,v=this.a.a.e
v.toString
x=this.b
w=x.w
w.toString
return v.$2(w,x.x)},
$S:0};(function aliases(){var x=D.abd.prototype
x.aSF=x.l})();(function installTearOffs(){var x=a._static_1
x(D,"cKv","d2_",0)})();(function inheritance(){var x=a.mixinHard,w=a.inheritMany,v=a.inherit
w(A.a7,[D.mm,D.h6,D.lM,D.Pl])
w(A.J,[D.ZE,D.avF])
v(D.MW,A.jL)
v(D.FY,A.a2)
v(D.abd,A.a1)
v(D.aE5,D.abd)
v(D.c10,A.hq)
v(D.c1_,A.jV)
v(D.c0Z,A.ju)
v(D.aE4,A.mc)
x(D.abd,A.c4)})()
A.jm(b.typeUniverse,JSON.parse('{"ZE":{"J":[],"l":[]},"FY":{"a2":[],"l":[]},"aE5":{"a1":["FY"]},"avF":{"J":[],"l":[]},"aE4":{"am":[]}}'))
var y={b:A.N("x<aJ>"),c:A.N("x<b>"),l:A.N("x<dr>"),e:A.N("x<l>"),h:A.N("x<y>")};(function constants(){var x=a.makeConstList
B.y8=new A.aM(16,1/0,16,1/0)
B.aei=new A.aM(0,1/0,54,1/0)
B.afa=new A.aJ(0,C.J,G.rN,F.fg,12)
B.ajT=new A.b(1,1,0.7215686274509804,0.8313725490196079,C.b)
B.I4=new A.b(1,1,0.9647058823529412,0.8784313725490196,C.b)
B.yA=new A.b(1,1,0.9568627450980393,0.8549019607843137,C.b)
B.al5=new A.b(1,0.10196078431372549,0.06274509803921569,0.03137254901960784,C.b)
B.alL=new A.b(0.9411764705882353,0.13333333333333333,0.08627450980392157,0.2196078431372549,C.b)
B.Ip=new A.b(1,1,0.9725490196078431,0.9254901960784314,C.b)
B.yF=new A.b(1,1,0.8470588235294118,0.6431372549019608,C.b)
B.IC=new A.b(1,0.8392156862745098,0.9176470588235294,1,C.b)
B.oh=new A.b(1,0.047058823529411764,0.027450980392156862,0.08627450980392157,C.b)
B.IS=new A.b(1,1,0.9607843137254902,0.7843137254901961,C.b)
B.IV=new A.b(1,1,0.3215686274509804,0.47843137254901963,C.b)
B.J0=new A.b(0.9176470588235294,0.07058823529411765,0.050980392156862744,0.1411764705882353,C.b)
B.Ja=new A.b(1,1,0.8980392156862745,0.7607843137254902,C.b)
B.Jj=new A.b(1,1,0.9568627450980393,0.8470588235294118,C.b)
B.zc=new A.b(1,1,0.9647058823529412,0.8941176470588236,C.b)
B.zj=new A.b(1,1,0.8627450980392157,0.5333333333333333,C.b)
B.aJ_=new A.b(1,1,0.8392156862745098,0.4392156862745098,C.b)
B.t_=new A.b(1,1,0.9176470588235294,0.7215686274509804,C.b)
B.zH=new A.b(1,1,0.984313725490196,0.9411764705882353,C.b)
B.La=new A.b(1,1,0.6980392156862745,0.8313725490196079,C.b)
B.aL5=new A.b(1,0.11372549019607843,0.07058823529411765,0.023529411764705882,C.b)
B.tC=new A.D(0,4,0,8)
B.aVg=new A.D(12,9,12,10)
B.tL=new A.D(20,16,20,20)
B.aYs=new A.D(5.5,1.6,5.5,1.6)
B.b1J=new A.ab(62996,"MaterialIcons",!1)
B.iB=new A.ab(63676,"MaterialIcons",!1)
B.Cj=new A.ab(983257,"MaterialIcons",!1)
B.Cm=new A.ab(983705,"MaterialIcons",!1)
B.kW=new A.ab(983706,"MaterialIcons",!1)
B.Un=x([0,0.28,0.72,1],y.h)
B.uQ=x([0,0.38,0.72,1],y.h)
B.T_=x([0,0.28,0.5,0.72,1],y.h)
B.bxA=new D.mm("tam_su","T\xe2m s\u1ef1 \u0111\xeam khuya")
B.bxF=new D.mm("acoustic","Acoustic / H\xe1t live")
B.bxC=new D.mm("bolero","Bolero")
B.bxD=new D.mm("nhac_co_phong","Nh\u1ea1c c\u1ed5 phong")
B.bxI=new D.mm("chua_lanh","Ch\u1eefa l\xe0nh")
B.bxH=new D.mm("ke_chuyen_ma","K\u1ec3 chuy\u1ec7n ma")
B.bxG=new D.mm("chill","Chill & Lofi")
B.bxJ=new D.mm("hoc_bai","H\u1ecdc b\xe0i c\xf9ng nhau")
B.bxE=new D.mm("lgbt","LGBT")
B.bxB=new D.mm("khac","Kh\xe1c")
B.pu=x([B.bxA,B.bxF,B.bxC,B.bxD,B.bxI,B.bxH,B.bxG,B.bxJ,B.bxE,B.bxB],A.N("x<mm>"))
B.pw=x([0,0.62,1],y.h)
B.Vh=x([],A.N("x<h6>"))
B.DC=new A.d(0,1.5)
B.pB=x([0,0.56,1],y.h)
B.bDw={nhaccodien:0,"nh\u1ea1c c\u1ed5 \u0111i\u1ec3n":1,talk:2,talkshow:3,"tr\xf2 chuy\u1ec7n":4,"acoustic/h\xe1t live":5,ballad:6,demnhac:7,"\u0111\xeam nh\u1ea1c":8,radio:9,game:10}
B.bBJ=new A.aY(B.bDw,["nhac_co_phong","nhac_co_phong","tam_su","tam_su","tam_su","acoustic","bolero","acoustic","acoustic","chill","khac"],A.N("aY<p,p>"))
B.bE6=new A.d(8,8)
B.bHG=new D.MW(0,"imperialGold")
B.w5=new D.MW(1,"celestialSakura")
B.bHH=new D.MW(2,"royalCrimson")
B.bHI=new D.MW(3,"vipEntrance")
B.bTf=new A.dr(G.oq,C.dy,3)
B.a9I=new A.r(!0,C.S,null,"BeVietnamPro",null,null,13.5,C.C,null,null,null,null,1.2,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.aMw=new A.b(1,0.10588235294117647,0.06274509803921569,0.01568627450980392,C.b)
B.c5r=new A.r(!0,B.aMw,null,"BeVietnamPro",null,null,10,C.cn,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.cax=new A.a_("V\xe0o ph\xf2ng",null,B.c5r,null,null,null,null,null,null,null,null)
B.arM=new A.b(0.9254901960784314,0.1803921568627451,0.03137254901960784,0.0784313725490196,C.b)
B.aIX=new A.b(0.9490196078431372,0.32941176470588235,0.06274509803921569,0.13333333333333333,C.b)
B.aKM=new A.b(0.9254901960784314,0.14901960784313725,0.027450980392156862,0.07058823529411765,C.b)
B.azn=new A.b(1,1,0.43137254901960786,0.43137254901960786,C.b)
B.an4=new A.b(1,0.8509803921568627,0.14901960784313725,0.2196078431372549,C.b)
B.atL=new A.b(1,1,0.596078431372549,0.6823529411764706,C.b)
B.arH=new A.b(1,1,0.6980392156862745,0.43137254901960786,C.b)
B.cky=new D.Pl(B.arM,B.aIX,B.aKM,F.L5,B.azn,E.yR,B.an4,B.yA,B.atL,E.Iq,F.oj,B.arH)
B.au5=new A.b(0.9333333333333333,0.10196078431372549,0.07058823529411765,0.0392156862745098,C.b)
B.aCy=new A.b(0.9568627450980393,0.2196078431372549,0.1411764705882353,0.06274509803921569,C.b)
B.aLg=new A.b(0.9333333333333333,0.09411764705882353,0.06274509803921569,0.0392156862745098,C.b)
B.aF7=new A.b(1,1,0.6588235294117647,0.24313725490196078,C.b)
B.aCI=new A.b(1,0.8980392156862745,0.6627450980392157,0.19607843137254902,C.b)
B.aH0=new A.b(1,0.10980392156862745,0.06666666666666667,0.01568627450980392,C.b)
B.aKh=new A.b(1,1,0.7607843137254902,0.8392156862745098,C.b)
B.aGN=new A.b(1,1,0.9725490196078431,0.8235294117647058,C.b)
B.aqr=new A.b(1,1,0.788235294117647,0.3607843137254902,C.b)
B.ckz=new D.Pl(B.au5,B.aCy,B.aLg,E.dO,B.aF7,C.yI,B.aCI,B.aH0,B.aKh,H.e5,B.aGN,B.aqr)
B.aIC=new A.b(0.9254901960784314,0.10588235294117647,0.054901960784313725,0.20392156862745098,C.b)
B.au6=new A.b(0.9490196078431372,0.22745098039215686,0.08627450980392157,0.29411764705882354,C.b)
B.aFI=new A.b(0.9254901960784314,0.13725490196078433,0.047058823529411764,0.20392156862745098,C.b)
B.aJm=new A.b(1,1,0.5803921568627451,0.8,C.b)
B.atA=new A.b(1,0.8470588235294118,0.2627450980392157,0.5411764705882353,C.b)
B.aLl=new A.b(1,1,0.7058823529411765,0.8470588235294118,C.b)
B.anM=new A.b(1,1,0.8745098039215686,0.9254901960784314,C.b)
B.ayA=new A.b(1,1,0.7137254901960784,0.9019607843137255,C.b)
B.ckA=new D.Pl(B.aIC,B.au6,B.aFI,B.zj,B.aJm,B.zc,B.atA,B.Ip,B.aLl,B.anM,I.yV,B.ayA)})();(function lazyInitializers(){var x=a.lazyFinal
x($,"dn0","cQF",()=>{var w=A.lf()
w.a=C.G
w.b=C.y
w.c=1.6
return w})
x($,"dmZ","cQD",()=>{var w=A.lf()
w.a=C.G
return w})
x($,"dmY","cQC",()=>{var w=A.lf()
w.a=C.G
w.d=C.Q
w.c=2
return w})
x($,"dn1","cQG",()=>A.lf())
x($,"dn_","cQE",()=>{var w=A.lf()
w.a=C.G
return w})
x($,"dn2","cQH",()=>{var w=A.k8()
w.iZ(0,-1)
w.hZ(0.86,-0.52,0.74,0.56,0,1)
w.hZ(-0.74,0.56,-0.86,-0.52,0,-1)
w.aA()
return w})
x($,"dn3","cyl",()=>{var w=A.k8()
w.iZ(0,-1)
w.kh(0,0,1,0)
w.kh(0,0,0,1)
w.kh(0,0,-1,0)
w.kh(0,0,0,-1)
w.aA()
return w})})()};
(a=>{a["ULB5nhxB/w5YEQgHFMmJJKwB+hw="]=a.current})($__dart_deferred_initializers__);