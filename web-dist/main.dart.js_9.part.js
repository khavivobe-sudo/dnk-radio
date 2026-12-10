((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,A,C,E,G,I,K,H,F,D={
aTm(d){var x,w,v,u
if(d==null||d.length===0)return null
x=C.e.N(d.toLowerCase())
w=B.bpk.h(0,x)
if(w==null)w=x
for(v=0;v<10;++v){u=B.ot[v]
if(u.a===w)return u}for(v=0;v<10;++v){u=B.ot[v]
if(u.b.toLowerCase()===x)return u}return null},
Gw(d){var x,w=D.aTm(d)
if(w!=null)return w.b
x=C.e.N(d==null?"":d)
return x.length===0?"T\u1ef1 do":x},
czM(d){return D.c7R(d)},
c7R(d){var x,w,v,u,t,s,r,q,p,o,n=null,m=d.h(0,"scheduledAt")
if(m==null)m=d.h(0,"startAt")
x=D.aCk(m==null?d.h(0,"scheduled_at"):m)
if(x==null){m=d.h(0,"startsAtMs")
w=D.c9u(m==null?d.h(0,"scheduledAtMs"):m)
if(w!=null)x=new A.ba(A.hl(w,0,!1),0,!1)}m=d.h(0,"id")
if(m==null)m=d.h(0,"scheduleId")
if(!(typeof m=="string"))m=m==null?"":A.m(m)
v=d.h(0,"title")
if(!(typeof v=="string"))v=v==null?"Ph\xf2ng Live":A.m(v)
u=x==null?new A.ba(Date.now(),0,!1).r2(36e8):x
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
q=A.hJ(q==null?d.h(0,"host"):q)
p=d.h(0,"status")
if(!(typeof p=="string"))p=p==null?"scheduled":A.m(p)
o=d.h(0,"roomId")
if(o==null)o=n
else o=typeof o=="string"?o:A.m(o)
return new D.fE(m,v,u,t,s,r,q,p,o,D.rT(d.h(0,"maxListeners"),100),D.c9g(d.h(0,"subscribedByMe")),D.rT(d.h(0,"subscriberCount"),0),D.aCk(d.h(0,"createdAt")))},
rT(d,e){var x
if(A.eL(d))return d
if(typeof d=="number")return C.c.an(d)
if(typeof d=="string"){x=A.dH(d,null)
return x==null?e:x}return e},
c9u(d){if(d==null)return null
if(A.eL(d))return d
if(typeof d=="number")return C.c.an(d)
if(typeof d=="string")return A.dH(d,null)
return null},
c9g(d){if(A.mB(d))return d
if(typeof d=="number")return d!==0
if(typeof d=="string")return d==="true"||d==="1"
return!1},
aCk(d){var x
if(d==null)return null
if(d instanceof A.ba)return d.j1()
if(typeof d=="number")return new A.ba(A.hl(C.c.an(d),0,!1),0,!1).j1()
x=A.m0(A.m(d))
return x==null?null:x.j1()},
lp:function lp(d,e){this.a=d
this.b=e},
fE:function fE(d,e,f,g,h,i,j,k,l,m,n,o,p){var _=this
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
Tg:function Tg(d,e){this.c=d
this.a=e},
aPz(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h=null,g=d.h(0,"kind"),f=J.cB(g==null?"admin_broadcast":g)
g=d.h(0,"style")
x=J.cB(g==null?"":g)
A:{if("royal_crimson"===x){g=B.buU
break A}if("celestial_sakura"===x){g=B.uB
break A}g=f==="vip_gift"?B.uB:B.buT
break A}w=A.bT(d.h(0,"remainingMs"))
v=w==null?h:C.c.an(w)
w=A.bT(d.h(0,"durationMs"))
u=w==null?h:C.c.an(w)
if(u==null)u=15e3
t=C.i.v(v==null?u:v,3500,3e4)
w=d.h(0,"senderName")
s=C.e.N(J.cB(w==null?"":w))
w=d.h(0,"receiverName")
r=C.e.N(J.cB(w==null?"":w))
w=d.h(0,"roomTitle")
q=C.e.N(J.cB(w==null?"":w))
w=d.h(0,"giftName")
p=C.e.N(J.cB(w==null?"":w))
w=d.h(0,"message")
if(w==null)w=d.h(0,"text")
o=C.e.N(J.cB(w==null?"":w))
w=f==="vip_gift"
if(w){n=q.length!==0?" t\u1ea1i ph\xf2ng \u300c"+q+"\u300d":""
m="\ud83c\udf20 "+s+" v\u1eeba t\u1eb7ng qu\xe0 VIP "+p+" \u0111\u1ebfn "+r+n+"!"}else m=o
n=d.h(0,"id")
n=J.cB(n==null?""+1000*Date.now():n)
l=o.length!==0?o:m
if(w)w="QU\xc0 VIP \u0110\u1ed8C QUY\u1ec0N"
else w=s.length!==0?"TH\xd4NG B\xc1O \xb7 "+s:"TH\xd4NG B\xc1O TO\xc0N PH\xd2NG"
k=A.bT(d.h(0,"senderVipTier"))
if(k!=null)C.c.an(k)
k=d.h(0,"roomId")
k=k==null?h:J.cB(k)
j=q.length!==0?q:h
i=d.h(0,"giftEmoji")
if(i!=null)J.cB(i)
return new D.kS(n,f,l,w,k,j,t,g,h)},
bIj(d,e,f,g){var x=d.a
J.ax(x.save())
x.translate(e.a,e.b)
d.aQ(f)
d.R($.cbn(),g)
x.restore()},
H8:function H8(d,e){this.a=d
this.b=e},
kS:function kS(d,e,f,g,h,i,j,k,l){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.w=h
_.x=i
_.Q=j
_.as=k
_.at=l},
BM:function BM(d,e,f,g,h){var _=this
_.c=d
_.d=e
_.e=f
_.f=g
_.a=h},
au7:function au7(d,e){var _=this
_.d=$
_.bC$=d
_.a_$=e
_.c=_.a=null},
bIm:function bIm(d){this.a=d},
bIl:function bIl(d,e,f,g,h){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h},
bIk:function bIk(d,e){this.a=d
this.b=e},
and:function and(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
Jk:function Jk(d,e,f,g,h,i,j,k,l,m,n,o){var _=this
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
au6:function au6(d,e,f,g,h){var _=this
_.b=d
_.c=e
_.d=f
_.e=g
_.a=h},
a4l:function a4l(){}},B
J=c[1]
A=c[0]
C=c[2]
E=c[52]
G=c[37]
I=c[49]
K=c[48]
H=c[29]
F=c[27]
D=a.updateHolder(c[16],D)
B=c[53]
D.lp.prototype={}
D.fE.prototype={
gbnC(){var x=this.e
return D.Gw(x==null?this.d:x)}}
D.Tg.prototype={
u(d){var x,w=null,v=this.c,u=v?7:10,t=v?3:5,s=C.F.i(0.86),r=A.E(999),q=A.Z(C.m.i(0.4),C.p,1),p=v?9:11
p=A.ay(F.Fa,v?9:11,p)
x=A.ay(w,w,v?5:7)
return A.y(w,A.D(A.a([p,x,A.o("\u0110ang k\u1ebft n\u1ed1i l\u1ea1i",w,w,w,w,w,A.ai(w,w,C.r,w,w,w,w,w,"BeVietnamPro",w,w,v?9.5:11,w,w,C.a_,w,1.1,!0,w,w,w,w,w,w,w,w),w,w,w)],y.e),C.j,w,C.f,C.w,0,w,w),C.k,w,w,new A.u(s,w,q,r,w,w,C.n),w,w,w,w,new A.C(u,t,u,t),w,w,w)}}
D.H8.prototype={
V(){return"PetalBannerTheme."+this.b}}
D.kS.prototype={}
D.BM.prototype={
X(){return new D.au7(null,null)}}
D.au7.prototype={
a4(){var x,w,v=this
v.ad()
x=A.bl(null,A.cK(0,0,C.i.v(v.a.c.Q,2500,35e3),0),null,1,null,v)
x.d0()
w=x.cv$
w.b=!0
w.a.push(new D.bIm(v))
v.d=x
x.fW(0)},
aJ(d){var x,w,v=this
v.aX(d)
x=v.a.c
if(d.c.a!==x.a){w=v.d
w===$&&A.d()
w.e=A.cK(0,0,C.i.v(x.Q,2500,35e3),0)
v.d.fW(0)}},
l(){var x=this.d
x===$&&A.d()
x.l()
this.aKl()},
bag(d){var x,w,v
switch(d.as.a){case 2:return B.c3M
case 1:return B.c3O
case 3:x=d.at
if(x==null)x=B.aAF
w=A.a8(B.afS,x,0.24)
w.toString
v=A.a8(B.ae9,x,0.35)
v.toString
return new D.Jk(B.Gb,w,B.Gb,x,E.HB,B.Fi,x,B.afh,v,B.qL,K.FL,x)
case 0:return B.c3N}},
u(d){var x,w,v=this,u=v.a.c,t=v.bag(u)
if(u.b==="vip_gift"){x=u.w
x=x!=null&&x.length!==0}else x=!1
if(x){x=v.a
w=x.e!=null&&u.w!=x.f}else w=!1
x=v.d
x===$&&A.d()
return new A.c1(A.c6(x,new D.bIl(v,u.Q/1000,w,u,t),new D.and(u,t,w,null)),null)}}
D.and.prototype={
u(d){var x,w,v,u,t,s,r,q,p,o,n,m,l=null,k="BeVietnamPro",j=this.c,i=j.b
if(i==="vip_gift")x=C.bZ
else x=i==="vip_entrance"?H.hm:B.aS4
i=A.E(14)
w=this.d
v=y.c
u=A.a([w.a,w.b,w.c],v)
t=w.d
s=A.Z(t.i(0.92),C.p,1.4)
r=w.e
q=A.a([new A.aJ(0,C.I,r.i(0.34),C.fo,16),B.aaa],y.b)
p=A.a([t,r],v)
o=A.Z(C.x.i(0.65),C.p,1)
p=A.y(l,A.bt(A.aH(x,B.aCr,l,l,18),l,l,l),C.k,l,l,new A.u(l,l,o,l,l,new A.ah(C.a9,C.af,C.l,p,l,l),C.Y),l,34,l,l,l,l,l,34)
o=A.E(999)
n=y.e
o=A.a([A.y(l,A.o(j.d,l,l,l,l,l,A.ai(l,l,w.w,l,l,l,l,l,k,l,l,8.5,l,l,C.cm,l,1.1,!0,l,0.35,l,l,l,l,l,l),l,l,l),C.k,l,l,new A.u(w.r,l,l,o,l,l,C.n),l,l,l,l,B.aOl,l,l,l)],n)
m=j.x
if(m!=null&&m.length!==0)C.d.D(o,A.a([F.b2,new A.bB(1,C.ad,A.o("Ph\xf2ng: "+m,l,1,C.B,l,l,A.ai(l,l,t,l,l,l,l,l,k,l,l,10.2,l,l,C.C,l,l,!0,l,l,l,l,l,l,l,l),l,l,l),l)],n))
j=A.a([p,C.aS,A.aa(A.N(A.a([A.D(o,C.j,l,C.f,C.h,0,l,l),H.c9,A.o(j.c,l,2,C.B,l,l,A.ai(l,l,w.f,l,l,l,l,l,k,l,l,12.2,l,l,C.C,l,1.28,!0,l,l,l,l,l,A.a([new A.dj(r.i(0.65),C.t,8),B.bFl],y.l),l,l),l,l,l)],n),C.A,l,C.f,C.w,0,C.o),1)],n)
if(this.e)C.d.D(j,A.a([C.K,A.y(l,B.bWb,C.k,l,l,new A.u(l,l,l,A.E(999),l,new A.ah(C.ar,C.aG,C.l,A.a([t,r],v),l,l),C.n),l,l,l,l,G.yY,l,l,l)],n))
return A.y(l,A.D(j,C.j,l,C.f,C.h,0,l,l),C.k,l,B.a9h,new A.u(l,l,s,i,q,new A.ah(C.ar,C.aG,C.l,u,l,l),C.n),l,l,l,l,B.aLh,l,l,1/0)}}
D.Jk.prototype={}
D.au6.prototype={
au(a7,a8){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e,d,a0,a1,a2,a3,a4,a5=a8.a,a6=a8.b
if(a5<=4||a6<=4)return
x=this.b
w=-a5*0.25+a5*1.5*C.c.M(x*0.42,1)
v=$.cpi()
u=this.d
t=u.d
s=y.c
v.sO(A.co(new A.c(w-58,0),new A.c(w+58,0),A.a([t.i(0),C.x.i(0.85),t.i(0)],s),C.di,C.l,null))
r=a5-14
a7.aO(new A.c(14,0.8),new A.c(r,0.8),v)
q=a6-0.8
a7.aO(new A.c(14,q),new A.c(r,q),v)
v=$.cpg()
v.r=t.i(0.85).gk()
D.bIj(a7,B.brE,3.2,v)
q=a5-8
D.bIj(a7,new A.c(q,8),3.2,v)
r=a6-8
D.bIj(a7,new A.c(8,r),3.2,v)
D.bIj(a7,new A.c(q,r),3.2,v)
p=12+(a5-24)*C.c.v(1-this.c,0,1)
if(p>13){v=$.cpf()
v.sO(A.co(new A.c(12,a6),new A.c(p,a6),A.a([u.e,C.x,t],s),C.di,C.l,null))
s=a6-1.6
a7.aO(new A.c(12,s),new A.c(p,s),v)}for(v=a7.a,o=u.y,t=x*1.4,s=a6+18,n=u.x,m=0;m<18;++m){l=Math.sin((m+11)*12.9898+78.233)*43758.5453
r=Math.floor(l)
k=Math.sin((m+37)*12.9898+78.233)*43758.5453
j=C.c.M(x*(0.24+0.14*(l-r))+(k-Math.floor(k)),1)
if(j<0.14)r=j/0.14
else r=j>0.74?(1-j)/0.26:1
i=C.c.v(r,0,1)
if(i<=0.02)continue
l=Math.sin((m+53)*12.9898+78.233)*43758.5453
r=Math.floor(l)
q=Math.sin(j*5.2+t+m)
k=Math.sin((m+71)*12.9898+78.233)*43758.5453
h=Math.sin(x*(2.6+(k-Math.floor(k)))+m*1.7)
g=(m&1)===0?n:o
f=$.cpj()
f.r=g.i(0.84*i).gk()
J.ax(v.save())
v.translate(a5*(0.04+0.92*(l-r))+q*10.5,-5+j*s)
l=Math.sin((m+89)*12.9898+78.233)*43758.5453
v.rotate((x*(0.9+0.8*(l-Math.floor(l)))+m)*180/3.141592653589793,0,0)
v.scale(3.1*(0.36+0.64*Math.abs(h)),4.6)
r=$.cpk()
e=f.F()
q=r.e
v.drawPath((q==null?r.e=new A.b9(r.gaR().a.snapshot()):q).a,e)
e.delete()
v.restore()}for(t=u.Q,s=a5*0.16,r=a5-20,q=a6*0.62+15,h=x*8.4,u=u.z,m=0;m<36;++m){l=Math.sin((m+113)*12.9898+78.233)*43758.5453
f=Math.floor(l)
k=Math.sin((m+149)*12.9898+78.233)*43758.5453
j=C.c.M(x*(0.4+0.26*(l-f))+(k-Math.floor(k)),1)
i=C.c.v(j<0.16?j/0.16:(1-j)/0.84,0,1)
if(i<=0.02)continue
d=Math.min(52,s)
a0=Math.max(d+24,r)
l=Math.sin((m+173)*12.9898+78.233)*43758.5453
a1=d+(a0-d)*(l-Math.floor(l))+Math.sin(j*6.5+m*1.3)*5.5
l=Math.sin((m+197)*12.9898+78.233)*43758.5453
a2=a6*(0.44+0.14*(l-Math.floor(l)))+j*q
a3=0.45+0.55*Math.sin(h+m*2.3)
if(C.i.M(m,3)===0)o=C.x
else o=(m&1)===0?u:t
f=$.cph()
f.r=o.i(C.c.v(i*a3*0.94,0,1)).gk()
if(C.i.M(m,4)===0){a4=2.1+1.8*a3
J.ax(v.save())
v.translate(a1,a2)
v.scale(a4,a4)
a4=$.cbn()
e=f.F()
f=a4.e
v.drawPath((f==null?a4.e=new A.b9(a4.gaR().a.snapshot()):f).a,e)
e.delete()
v.restore()}else{e=f.F()
v.drawCircle(a1,a2,0.9+1.1*a3,e)
e.delete()}}},
bK(d){return d.b!==this.b||d.c!==this.c}}
D.a4l.prototype={
l(){var x=this,w=x.a_$
if(w!=null)w.K(x.gbQ())
x.a_$=null
x.a3()},
b1(){this.ba()
this.b9()
this.bR()}}
var z=a.updateTypes(["fE(aL<q,@>)"])
D.bIm.prototype={
$1(d){if(d===C.bf)this.a.a.d.$0()},
$S:15}
D.bIl.prototype={
$2(d,e){var x,w,v,u,t,s,r,q,p=this,o=null,n=p.a,m=n.d
m===$&&A.d()
m=m.x
m===$&&A.d()
x=p.b
w=m*x
v=C.c.v(w/0.55,0,1)
u=C.c.v((x-w)/0.55,0,1)
x=C.b4.ac(v)
t=E.yb.ac(u)
s=C.c.v(Math.min(v,u),0,1)
r=p.c
q=r?new D.bIk(n,p.d):o
n.a.toString
return A.c6L(A.fq(A.cL(A.aK(C.fh,new A.J(C.nQ,A.bV(e,new D.au6(w,m,p.e,!0,o),!1,o,o,C.a3,!1),o),C.u,!1,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,o,q,o,o,o,o,o,o,!1,C.G),!r,o),s),!0,new A.c((1-x)*0.22-(1-t)*0.16,0))},
$S:883}
D.bIk.prototype={
$0(){var x,w,v=this.a.a.e
v.toString
x=this.b
w=x.w
w.toString
return v.$2(w,x.x)},
$S:0};(function aliases(){var x=D.a4l.prototype
x.aKl=x.l})();(function installTearOffs(){var x=a._static_1
x(D,"cm0","czM",0)})();(function inheritance(){var x=a.mixinHard,w=a.inheritMany,v=a.inherit
w(A.a7,[D.lp,D.fE,D.kS,D.Jk])
w(A.H,[D.Tg,D.and])
v(D.H8,A.jo)
v(D.BM,A.Y)
v(D.a4l,A.W)
v(D.au7,D.a4l)
v(D.bIm,A.fR)
v(D.bIl,A.jB)
v(D.bIk,A.iP)
v(D.au6,A.lZ)
x(D.a4l,A.bS)})()
A.iH(b.typeUniverse,JSON.parse('{"Tg":{"H":[],"f":[]},"BM":{"Y":[],"f":[]},"au7":{"W":["BM"]},"and":{"H":[],"f":[]},"au6":{"aq":[]},"wN":{"aq":[]}}'))
var y={b:A.ae("A<aJ>"),c:A.ae("A<b>"),l:A.ae("A<dj>"),e:A.ae("A<f>"),h:A.ae("A<v>")};(function constants(){var x=a.makeConstList
B.wE=new A.aF(16,1/0,16,1/0)
B.a9h=new A.aF(0,1/0,54,1/0)
B.aaa=new A.aJ(0,C.I,G.qB,F.fn,12)
B.ae9=new A.b(1,1,0.7215686274509804,0.8313725490196079,C.b)
B.Fi=new A.b(1,1,0.9647058823529412,0.8784313725490196,C.b)
B.Fl=new A.b(1,1,0.9568627450980393,0.8549019607843137,C.b)
B.afh=new A.b(1,0.10196078431372549,0.06274509803921569,0.03137254901960784,C.b)
B.afS=new A.b(0.9411764705882353,0.13333333333333333,0.08627450980392157,0.2196078431372549,C.b)
B.x4=new A.b(1,1,0.8470588235294118,0.6431372549019608,C.b)
B.FP=new A.b(1,0.8392156862745098,0.9176470588235294,1,C.b)
B.x9=new A.b(1,0.047058823529411764,0.027450980392156862,0.08627450980392157,C.b)
B.G1=new A.b(1,1,0.9607843137254902,0.7843137254901961,C.b)
B.G3=new A.b(1,1,0.3215686274509804,0.47843137254901963,C.b)
B.Gb=new A.b(0.9176470588235294,0.07058823529411765,0.050980392156862744,0.1411764705882353,C.b)
B.xA=new A.b(1,1,0.9647058823529412,0.8941176470588236,C.b)
B.Ha=new A.b(1,1,0.8627450980392157,0.5333333333333333,C.b)
B.aAF=new A.b(1,1,0.8392156862745098,0.4392156862745098,C.b)
B.qL=new A.b(1,1,0.9176470588235294,0.7215686274509804,C.b)
B.xX=new A.b(1,1,0.984313725490196,0.9411764705882353,C.b)
B.aCr=new A.b(1,0.11372549019607843,0.07058823529411765,0.023529411764705882,C.b)
B.rg=new A.C(0,4,0,8)
B.aLh=new A.C(12,9,12,10)
B.rn=new A.C(20,16,20,20)
B.aOl=new A.C(5.5,1.6,5.5,1.6)
B.aS4=new A.a9(62996,"MaterialIcons",!1)
B.hl=new A.a9(63676,"MaterialIcons",!1)
B.An=new A.a9(983257,"MaterialIcons",!1)
B.Ar=new A.a9(983705,"MaterialIcons",!1)
B.lS=new A.a9(983706,"MaterialIcons",!1)
B.Qw=x([0,0.28,0.72,1],y.h)
B.tu=x([0,0.38,0.72,1],y.h)
B.P8=x([0,0.28,0.5,0.72,1],y.h)
B.blf=new D.lp("tam_su","T\xe2m s\u1ef1 \u0111\xeam khuya")
B.blk=new D.lp("acoustic","Acoustic / H\xe1t live")
B.blh=new D.lp("bolero","Bolero")
B.bli=new D.lp("nhac_co_phong","Nh\u1ea1c c\u1ed5 phong")
B.bln=new D.lp("chua_lanh","Ch\u1eefa l\xe0nh")
B.blm=new D.lp("ke_chuyen_ma","K\u1ec3 chuy\u1ec7n ma")
B.bll=new D.lp("chill","Chill & Lofi")
B.blo=new D.lp("hoc_bai","H\u1ecdc b\xe0i c\xf9ng nhau")
B.blj=new D.lp("lgbt","LGBT")
B.blg=new D.lp("khac","Kh\xe1c")
B.ot=x([B.blf,B.blk,B.blh,B.bli,B.bln,B.blm,B.bll,B.blo,B.blj,B.blg],A.ae("A<lp>"))
B.ou=x([0,0.62,1],y.h)
B.Rn=x([],A.ae("A<fE>"))
B.Zq=new A.c(0,1.5)
B.oy=x([0,0.56,1],y.h)
B.br6={nhaccodien:0,"nh\u1ea1c c\u1ed5 \u0111i\u1ec3n":1,talk:2,talkshow:3,"tr\xf2 chuy\u1ec7n":4,"acoustic/h\xe1t live":5,ballad:6,demnhac:7,"\u0111\xeam nh\u1ea1c":8,radio:9,game:10}
B.bpk=new A.aR(B.br6,["nhac_co_phong","nhac_co_phong","tam_su","tam_su","tam_su","acoustic","bolero","acoustic","acoustic","chill","khac"],A.ae("aR<q,q>"))
B.brE=new A.c(8,8)
B.buT=new D.H8(0,"imperialGold")
B.uB=new D.H8(1,"celestialSakura")
B.buU=new D.H8(2,"royalCrimson")
B.buV=new D.H8(3,"vipEntrance")
B.bFl=new A.dj(G.xx,C.dv,3)
B.a5m=new A.p(!0,C.S,null,"BeVietnamPro",null,null,13.5,C.C,null,null,null,null,1.2,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.aDJ=new A.b(1,0.10588235294117647,0.06274509803921569,0.01568627450980392,C.b)
B.bRi=new A.p(!0,B.aDJ,null,"BeVietnamPro",null,null,10,C.cm,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null,null)
B.bWb=new A.X("V\xe0o ph\xf2ng",null,B.bRi,null,null,null,null,null,null,null,null)
B.alb=new A.b(0.9254901960784314,0.1803921568627451,0.03137254901960784,0.0784313725490196,C.b)
B.aAE=new A.b(0.9490196078431372,0.32941176470588235,0.06274509803921569,0.13333333333333333,C.b)
B.aCc=new A.b(0.9254901960784314,0.14901960784313725,0.027450980392156862,0.07058823529411765,C.b)
B.arW=new A.b(1,1,0.43137254901960786,0.43137254901960786,C.b)
B.ah2=new A.b(1,0.8509803921568627,0.14901960784313725,0.2196078431372549,C.b)
B.an_=new A.b(1,1,0.596078431372549,0.6823529411764706,C.b)
B.al6=new A.b(1,1,0.6980392156862745,0.43137254901960786,C.b)
B.c3M=new D.Jk(B.alb,B.aAE,B.aCc,F.I6,B.arW,E.Gf,B.ah2,B.Fl,B.an_,E.FC,F.nq,B.al6)
B.ani=new A.b(0.9333333333333333,0.10196078431372549,0.07058823529411765,0.0392156862745098,C.b)
B.auO=new A.b(0.9568627450980393,0.2196078431372549,0.1411764705882353,0.06274509803921569,C.b)
B.aCA=new A.b(0.9333333333333333,0.09411764705882353,0.06274509803921569,0.0392156862745098,C.b)
B.ax6=new A.b(1,1,0.6588235294117647,0.24313725490196078,C.b)
B.aka=new A.b(1,1,0.9607843137254902,0.8470588235294118,C.b)
B.auX=new A.b(1,0.8980392156862745,0.6627450980392157,0.19607843137254902,C.b)
B.ayS=new A.b(1,0.10980392156862745,0.06666666666666667,0.01568627450980392,C.b)
B.aBM=new A.b(1,1,0.7607843137254902,0.8392156862745098,C.b)
B.ayE=new A.b(1,1,0.9725490196078431,0.8235294117647058,C.b)
B.ajZ=new A.b(1,1,0.788235294117647,0.3607843137254902,C.b)
B.c3N=new D.Jk(B.ani,B.auO,B.aCA,E.dB,B.ax6,B.aka,B.auX,B.ayS,B.aBM,H.e5,B.ayE,B.ajZ)
B.aAm=new A.b(0.9254901960784314,0.10588235294117647,0.054901960784313725,0.20392156862745098,C.b)
B.anj=new A.b(0.9490196078431372,0.22745098039215686,0.08627450980392157,0.29411764705882354,C.b)
B.axC=new A.b(0.9254901960784314,0.13725490196078433,0.047058823529411764,0.20392156862745098,C.b)
B.aAV=new A.b(1,1,0.5803921568627451,0.8,C.b)
B.amR=new A.b(1,0.8470588235294118,0.2627450980392157,0.5411764705882353,C.b)
B.ahL=new A.b(1,1,0.9725490196078431,0.9254901960784314,C.b)
B.aCF=new A.b(1,1,0.7058823529411765,0.8470588235294118,C.b)
B.ahG=new A.b(1,1,0.8745098039215686,0.9254901960784314,C.b)
B.arj=new A.b(1,1,0.7137254901960784,0.9019607843137255,C.b)
B.c3O=new D.Jk(B.aAm,B.anj,B.axC,B.Ha,B.aAV,B.xA,B.amR,B.ahL,B.aCF,B.ahG,I.xj,B.arj)})();(function lazyInitializers(){var x=a.lazyFinal
x($,"cQk","cpi",()=>{var w=A.kn()
w.a=C.J
w.b=C.y
w.c=1.6
return w})
x($,"cQi","cpg",()=>{var w=A.kn()
w.a=C.J
return w})
x($,"cQh","cpf",()=>{var w=A.kn()
w.a=C.J
w.d=C.P
w.c=2
return w})
x($,"cQl","cpj",()=>A.kn())
x($,"cQj","cph",()=>{var w=A.kn()
w.a=C.J
return w})
x($,"cQm","cpk",()=>{var w=A.jj()
w.iq(0,-1)
w.hu(0.86,-0.52,0.74,0.56,0,1)
w.hu(-0.74,0.56,-0.86,-0.52,0,-1)
w.aI()
return w})
x($,"cQn","cbn",()=>{var w=A.jj()
w.iq(0,-1)
w.jt(0,0,1,0)
w.jt(0,0,0,1)
w.jt(0,0,-1,0)
w.jt(0,0,0,-1)
w.aI()
return w})})()};
(a=>{a["sJ9NuyhggrbDMcgcrRLWoWT/5r0="]=a.current})($__dart_deferred_initializers__);