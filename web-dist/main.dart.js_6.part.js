((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
cJV(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aCe(d.h(0,"notification")),h=i.gd7(i)?i:d,g=B.ia(A.aCe(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.bhp[x]
v=A.ii(h.h(0,w))
if(v!=null&&!g.aP(w))g.t(0,w,v)}for(u=C.bnz.ghK(),u=u.gaH(u);u.B();){t=u.gY()
s=A.ii(A.aCe(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d_(t.b,new A.c3v(s))}r=j.a=A.cFD(h,C.bd7)
if(r.gam(r))j.a=A.aCe(g.h(0,"actor"))
u=j.a
if(u.gd7(u)){g.d_("actor",new A.c3w(j))
q=A.ii(j.a.h(0,"id"))
if(q==null)q=A.ii(j.a.h(0,"userId"))
if(q!=null)g.d_("actorId",new A.c3x(q))}u=A.ii(h.h(0,"type"))
if(u==null)u=A.ii(h.h(0,"event"))
if(u==null)u=A.ii(h.h(0,"kind"))
if(u==null)u=A.ii(h.h(0,"notificationType"))
if(u==null)u=A.ii(g.h(0,"type"))
p=A.cK2(u==null?A.ii(g.h(0,"event")):u)
u=A.ii(j.a.h(0,k))
if(u==null)u=A.ii(j.a.h(0,"name"))
o=u==null?A.ii(j.a.h(0,"username")):u
if(o==null)o=A.ii(g.h(0,k))
u=A.ii(h.h(0,"title"))
n=u==null?A.ii(h.h(0,"heading")):u
if(n==null)n=A.cIq(p,o)
u=A.ii(h.h(0,"body"))
if(u==null)u=A.ii(h.h(0,"message"))
if(u==null)u=A.ii(h.h(0,"text"))
m=u==null?A.ii(h.h(0,"content")):u
if(m==null)m=A.cIp(p,o)
u=A.c9m(h.h(0,"createdAt"))
if(u==null)u=A.c9m(h.h(0,"created_at"))
l=u==null?A.c9m(h.h(0,"timestamp")):u
if(l==null)l=new B.ba(Date.now(),0,!1)
u=A.ii(h.h(0,"id"))
if(u==null)u=A.ii(h.h(0,"notificationId"))
s=u==null?A.ii(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.lb(u)
if(!(t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1"))){u=h.h(0,"isRead")
t=J.lb(u)
u=t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1")}else u=!0
return new B.k5(s,p,n,m,g,u,l)},
cK2(d){var x,w="like",v="comment",u="room_live",t=D.e.N(d==null?"":d)
t=B.k2(t.toLowerCase(),":","_")
t=B.k2(t,"-","_")
x=B.k2(t," ","_")
if(x.length===0)return"system"
switch(x){case"new_follower":case"user_follow":case"followed":case"follow_new":return"follow"
case"post_like":case"like_post":case"liked":return w
case"post_comment":case"comment_post":case"commented":return v
case"room_started":case"stream_started":case"live_started":case"live":case"room_live":return u
case"gift_received":case"gift_sent":return"gift"
case"seat_requested":case"seat_invite":case"seat_invited":case"seat":return"seat_request"
case"admin_warning":case"warning":return"warning"
case"report_resolved":case"report_new":return"report"
case"banned":case"ban":case"unban":return"admin"
case"new_notification":return"system"
default:if(D.e.bL(x,"follow_"))return"follow"
if(D.e.bL(x,w))return w
if(D.e.bL(x,v))return v
if(D.e.bL(x,"room_")||D.e.A(x,"live"))return u
return x}},
cIq(d,e){var x=D.e.N(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
switch(d){case"follow":return w+" \u0111\xe3 theo d\xf5i b\u1ea1n"
case"like":return w+" \u0111\xe3 th\xedch b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n"
case"comment":return w+" \u0111\xe3 b\xecnh lu\u1eadn b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n"
case"room_live":return w+" v\u1eeba m\u1edf ph\xf2ng Live"
case"gift":return w+" \u0111\xe3 t\u1eb7ng qu\xe0 cho b\u1ea1n"
case"seat_request":return w+" xin l\xean gh\u1ebf mic"
case"report":return"B\xe1o c\xe1o c\u1ee7a b\u1ea1n \u0111\xe3 \u0111\u01b0\u1ee3c x\u1eed l\xfd"
case"warning":return"C\u1ea3nh b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb"
case"admin":return"Th\xf4ng b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb"
default:return"Th\xf4ng b\xe1o m\u1edbi"}},
cIp(d,e){var x=D.e.N(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
switch(d){case"follow":return w+" b\u1eaft \u0111\u1ea7u theo d\xf5i b\u1ea1n."
case"like":return w+" \u0111\xe3 th\u1ea3 tim b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n."
case"comment":return w+" v\u1eeba \u0111\u1ec3 l\u1ea1i b\xecnh lu\u1eadn cho b\xe0i vi\u1ebft c\u1ee7a b\u1ea1n."
case"room_live":return w+" \u0111ang ph\xe1t s\xf3ng. Nh\u1ea5n \u0111\u1ec3 v\xe0o ph\xf2ng Live."
case"gift":return w+" v\u1eeba g\u1eedi t\u1eb7ng b\u1ea1n m\u1ed9t m\xf3n qu\xe0."
case"seat_request":return w+" mu\u1ed1n l\xean gh\u1ebf mic trong ph\xf2ng c\u1ee7a b\u1ea1n."
case"report":return"Ban qu\u1ea3n tr\u1ecb \u0111\xe3 xem x\xe9t b\xe1o c\xe1o c\u1ee7a b\u1ea1n."
case"warning":return"B\u1ea1n v\u1eeba nh\u1eadn m\u1ed9t c\u1ea3nh b\xe1o t\u1eeb Ban qu\u1ea3n tr\u1ecb DNK Radio."
case"admin":return"B\u1ea1n c\xf3 m\u1ed9t c\u1eadp nh\u1eadt m\u1edbi t\u1eeb Ban qu\u1ea3n tr\u1ecb."
default:return"Nh\u1ea5n \u0111\u1ec3 xem chi ti\u1ebft."}},
aCe(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cU(0,new A.c0i(),y.N,y.z)
return B.G(y.N,y.z)},
cFD(d,e){var x,w
for(x=0;x<4;++x){w=A.aCe(d.h(0,e[x]))
if(w.gd7(w))return w}return B.G(y.N,y.z)},
ii(d){var x
if(typeof d=="string"){x=D.e.N(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
c9m(d){var x,w,v
if(d==null)return null
if(d instanceof B.ba)return d
if(typeof d=="number")return new B.ba(B.hl(D.c.an(d),0,!0),0,!0).j1()
x=B.m(d)
w=B.dH(x,null)
if(w!=null&&x.length>=10)return new B.ba(B.hl(w,0,!0),0,!0).j1()
v=B.m0(x)
return v==null?null:v.j1()},
c3v:function c3v(d){this.a=d},
c3w:function c3w(d){this.a=d},
c3x:function c3x(d){this.a=d},
c0i:function c0i(){},
cfR(d,e){var x,w=$.Sg,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a3W()
v=B.a([],y.d)
x=new A.Sf(d,e,d.e,v,C.AX,$.ao())
x.b48()
return $.Sg=x},
cy1(){var x=$.Sg
$.Sg=null
if(x==null||x.as)return
x.a3W()
x.e=C.AX
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.Z()},
Sf:function Sf(d,e,f,g,h,i){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=0
_.r=null
_.w=!1
_.x=!0
_.at=_.as=_.z=_.y=!1
_.ax=null
_.cx$=0
_.cy$=i
_.dx$=_.db$=0},
b_x:function b_x(){},
b_y:function b_y(d){this.a=d},
b_I:function b_I(d){this.a=d},
b_J:function b_J(){},
b_M:function b_M(){},
b_L:function b_L(){},
b_K:function b_K(){},
b_A:function b_A(d){this.a=d},
b_B:function b_B(){},
b_C:function b_C(){},
b_F:function b_F(d){this.a=d},
b_G:function b_G(){},
b_H:function b_H(){},
b_D:function b_D(){},
b_E:function b_E(){},
b_z:function b_z(){},
atB:function atB(){},
ue:function ue(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
av7:function av7(d,e){var _=this
_.d=$
_.bC$=d
_.a_$=e
_.c=_.a=null},
asq:function asq(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
a4r:function a4r(){},
b8q(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.UQ(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a1C:function a1C(d,e){this.a=d
this.b=e},
bT2:function bT2(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
_.as=p
_.at=q
_.ax=r
_.ay=s
_.ch=t
_.CW=u
_.cx=v
_.cy=w
_.db=x
_.dx=a0
_.dy=a1
_.fr=a2
_.fx=a3
_.fy=a4
_.go=a5
_.id=a6
_.k1=a7
_.k2=a8
_.k3=a9
_.k4=b0
_.ok=b1
_.p1=b2
_.p2=b3
_.p3=b4
_.p4=b5
_.R8=b6
_.RG=b7
_.rx=b8
_.ry=b9
_.to=c0},
UQ:function UQ(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
_.c=d
_.e=e
_.f=f
_.w=g
_.x=h
_.y=i
_.z=j
_.as=k
_.ax=l
_.dx=m
_.fr=n
_.fy=o
_.k4=p
_.ok=q
_.a=r},
ay0:function ay0(d,e){var _=this
_.f=_.e=_.d=null
_.ah$=d
_.aU$=e
_.c=_.a=null},
aBN:function aBN(){},
c2a(d,e,f,g,h){return d==null?null:d.hx(new B.F(f,h,g,e))},
b0A:function b0A(d){this.a=d},
ahd:function ahd(){},
b3V:function b3V(d,e,f){this.a=d
this.b=e
this.c=f},
TN:function TN(){},
c7O:function c7O(d){this.a=d},
awr:function awr(){},
aws:function aws(){},
aiG:function aiG(){},
UU:function UU(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
YV:function YV(d,e){this.c=d
this.a=e},
YW:function YW(){this.c=this.a=this.d=null},
ay8:function ay8(d,e,f){var _=this
_.p1=d
_.c=_.b=_.a=_.CW=_.ay=_.p2=null
_.d=$
_.e=e
_.r=_.f=null
_.w=f
_.z=_.y=null
_.Q=!1
_.as=!0
_.at=!1},
bT3:function bT3(d,e,f){this.a=d
this.b=e
this.c=f},
Lj:function Lj(){},
a0P:function a0P(){},
aya:function aya(d,e,f){this.c=d
this.d=e
this.a=f},
awt:function awt(d,e,f,g){var _=this
_.yR$=d
_.y1=$
_.y2=!0
_.bt=0
_.bH=!1
_.E=e
_.J$=f
_.b=_.dy=null
_.c=0
_.y=_.d=null
_.z=!0
_.Q=null
_.as=!1
_.at=null
_.ay=$
_.ch=g
_.CW=!1
_.cx=$
_.cy=!0
_.db=!1
_.dx=$},
aBC:function aBC(){},
aiF(d,e){return new E.UT(new E.rj(d,e,!0,!0,!0,0,E.Mb(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.Sf.prototype={
b48(){var x,w,v=this
v.at=!1
$.aig.I(0,A.cm8())
x=v.d
w=v.b
x.push(w.bO("notification:new").qf(v.gbtT(),new A.b_x()))
x.push(w.gOI().b_(new A.b_y(v)))
$.ar.bJ$.push(v)
v.ir(!0)},
q_(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.f2)x.ir(!0)},
btU(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.cJV(d)
w=B.a([x],y.e)
t=r.e
J.i3(w,new B.aw(t,new A.b_I(x),B.am(t).j("aw<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cc4(w,0,200)
r.f=new B.aw(w,new A.b_J(),B.eA(w).j("aw<1>")).gU(0)
r.x=!1
r.ax=null
r.Z()}catch(s){v=B.O(s)
u=B.bo(s)
B.dJ().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
ir(d){return this.bzP(d)},
abb(){return this.ir(!1)},
bzP(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$ir=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||s.at){x=1
break}o=s.c
n=!1
if(o!=null)if(o.length!==0){n=s.a.e
n=(n==null?"":n).length===0||n!==o}if(n){x=1
break}if(!d){s.x=s.e.length===0
s.ax=null
s.Z()}u=4
x=7
return B.e(s.a.bwS(30),$async$ir)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.aw(n,new A.b_M(),B.am(n).j("aw<1>")).gU(0)
s.x=!1
s.ax=null
s.Z()
u=2
x=6
break
case 4:u=3
k=t.pop()
n=B.O(k)
if(n instanceof B.aB){q=n
if(s.as){x=1
break}s.x=!1
s.ax=q
s.Z()}else{p=n
if(s.as){x=1
break}s.x=!1
s.ax=p
s.Z()}x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$ir,w)},
XK(){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$XK=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.Z()
u=4
x=7
return B.e(s.a.M6(s.r,30),$async$XK)
case 7:r=e
if(s.as){x=1
break}p=B.a1(s.e,y.I)
q=p
J.i3(q,r.a)
s.e=q
s.r=r.b
q=r.b
s.w=q!=null&&q.length!==0
s.y=!1
s.Z()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(s.as){x=1
break}s.y=!1
s.Z()
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$XK,w)},
DD(d){return this.bwo(d)},
bwo(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$DD=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.T)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.k5(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.aw(q,new A.b_L(),y._).gU(0)
s.Z()
u=4
x=7
return B.e(s.a.bwl(B.a([n],y.s)),$async$DD)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.O(i)
B.dJ().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$DD,w)},
XO(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$XO=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.T)(o),++m){l=o[m]
p.push(new B.k5(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.Z()
u=4
x=7
return B.e(r.a.bwk(!0),$async$XO)
case 7:$.mI().a7h()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.aw(p,new A.b_K(),B.eA(p).j("aw<1>")).gU(0)}throw j
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.Z()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$XO,w)},
VZ(d){return this.br_(d)},
br_(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$VZ=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.am(q).j("aw<1>")
p=B.a1(new B.aw(q,new A.b_A(d),p),p.j("V.E"))
s.e=p
s.f=new B.aw(p,new A.b_B(),B.am(p).j("aw<1>")).gU(0)
s.Z()
u=4
x=7
return B.e(s.a.ek("DELETE","/api/v1/notifications/"+d.a),$async$VZ)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.aw(p,new A.b_C(),B.eA(p).j("aw<1>")).gU(0)
s.Z()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VZ,w)},
W0(d){return this.br0(d)},
br0(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$W0=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.am(q).j("aw<1>")
p=B.a1(new B.aw(q,new A.b_F(d),p),p.j("V.E"))
s.e=p
s.f=new B.aw(p,new A.b_G(),B.am(p).j("aw<1>")).gU(0)
s.Z()
u=4
p=B.a1(d,B.x(d).c)
x=7
return B.e(s.a.bqY(p),$async$W0)
case 7:if(s.f===0)$.mI().a7h()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.aw(p,new A.b_H(),B.eA(p).j("aw<1>")).gU(0)
s.Z()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$W0,w)},
W_(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$W_=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.am(p).j("aw<1>")
o=B.a1(new B.aw(p,new A.b_D(),o),o.j("V.E"))
r.e=o
r.f=o.length
r.Z()
u=4
x=7
return B.e(r.a.bqZ(!0),$async$W_)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.aw(o,new A.b_E(),B.eA(o).j("aw<1>")).gU(0)}throw m
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.Z()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$W_,w)},
VX(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$VX=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.AX
r.f=0
r.r=null
r.w=!1
r.Z()
u=4
x=7
return B.e(r.a.bqX(!0),$async$VX)
case 7:$.mI().a7h()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.aw(o,new A.b_z(),B.eA(o).j("aw<1>")).gU(0)}throw n
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.Z()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VX,w)},
a3W(){var x,w,v
this.at=!0
$.aig.L(0,A.cm8())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.T)(x),++v)x[v].W()
D.d.a2(x)
$.ar.jT(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a3W()
if($.Sg===x)$.Sg=null
x.eB()}}
A.atB.prototype={}
A.ue.prototype={
X(){return new A.av7(null,null)}}
A.av7.prototype={
gei(){var x,w=this,v=w.d
if(v===$){x=B.bl(null,C.aJv,null,1,null,w)
w.d!==$&&B.ap()
w.d=x
v=x}return v},
a4(){this.ad()
this.a.toString
this.gei().jU(!0)},
bz(){this.cH()
this.rz()},
aJ(d){this.aX(d)
this.a.toString},
rz(){var x,w,v=this,u=v.c
u.toString
x=B.j3(u)
v.a.toString
if(x){u=v.gei()
w=u.r
if(w!=null&&w.a!=null)u.aW()}else{u=v.gei()
w=u.r
if(!(w!=null&&w.a!=null))u.jU(!0)}},
l(){this.gei().l()
this.aKr()},
u(d){var x=null,w=this.a.c,v=w*2.4,u=B.j3(d),t=u?x:this.gei()
return new B.c1(B.ay(B.bV(x,x,!1,x,new A.asq(t,w,this.a.d,t),D.a3,!1),v,v),x)}}
A.asq.prototype={
au(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.d()
x=s}if(x==null)x=1
w=new B.c(e.a*0.5,e.b*0.5)
v=e.gen()*0.5
$.I()
s=B.r()
u=this.d
s.sO(new B.cO(D.z,0.5,D.l,t,0,B.a([u.i(0.24+0.3*x),u.i(0)],y.O),t,t).aE(B.cp(w,v)))
d.aa(w,v,s)
s=B.r()
s.r=u.gk()
d.aa(w,this.c*0.5*(0.92+0.08*x),s)},
bK(d){return d.c!==this.c||!d.d.n(0,this.d)||d.b!=this.b}}
A.a4r.prototype={
l(){var x=this,w=x.a_$
if(w!=null)w.K(x.gbQ())
x.a_$=null
x.a3()},
b1(){this.ba()
this.b9()
this.bR()}}
A.a1C.prototype={
V(){return"_SliverAppVariant."+this.b}}
A.bT2.prototype={
gLZ(){return this.dx},
gvK(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
ats(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gvK()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gvK()-x
v=u}t=o.p3
A:{if(C.a6Z===t){u=o.c
break A}if(C.c6M===t||C.c6N===t){u=v?1:0
u=B.EF(o.c,F.yc,D.dT,u)
break A}u=n}s=o.gvK()
r=Math.max(x,o.gvK()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bC(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a5,n):p
p=v?o.w:0
return B.ced(E.fh(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
Fd(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.n(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
p(d){return"<optimized out>#"+B.cx(this)+"(topPadding: "+D.c.aL(this.dy,1)+", bottomHeight: "+D.c.aL(this.k4,1)+", ...)"},
ga_W(){return this.ry},
ga_K(){return this.to}}
A.UQ.prototype={
X(){return new A.ay0(null,null)}}
A.ay0.prototype={
bkH(){this.a.toString
var x=this.d=null
this.f=D.on.tK(!1,!1)?C.buS:x},
bkJ(){this.a.toString
this.e=null},
a4(){this.ad()
this.bkH()
this.bkJ()},
aJ(d){this.aX(d)
this.a.toString},
u(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aC(a2,D.c1,a0).w.r.b
w=e.a
v=w.k4
u=v+a1+x
switch(0){case 0:t=w.fr
s=w.w
break}v=w.c
r=w.e
q=w.f
p=w.x
o=w.y
n=w.z
m=w.as
l=w.ax
k=w.dx
j=e.d
i=e.e
h=e.f
g=w.k4
w=w.ok
a0=B.aC(a2,d,a0).w
e.a.toString
f=p==null?d:p.d.b
if(f==null)f=0
return B.aeX(new A.UU(new A.bT2(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.a6Z,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aBN.prototype={
b1(){this.ba()
this.b9()
this.fU()},
l(){var x=this,w=x.aU$
if(w!=null)w.K(x.gfH())
x.aU$=null
x.a3()}}
A.b0A.prototype={}
A.ahd.prototype={
gJR(){var x,w=this
if(w.J$==null)return 0
switch(B.cv(y.S.a(B.a2.prototype.gak.call(w)).a).a){case 1:x=w.J$.gH().b
break
case 0:x=w.J$.gH().a
break
default:x=null}return x},
aAn(d,e){},
aq(){this.y2=!0
this.a0a()},
bvF(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bt!==u||v.bH!==f){v.Ly(new A.b3V(v,u,f),y.S)
v.bt=u
v.bH=f
v.y2=!1}x=v.E!=null&&y.S.a(B.a2.prototype.gak.call(v)).d===0?0+Math.abs(y.S.a(B.a2.prototype.gak.call(v)).f):0
w=v.J$
if(w!=null)w.dO(y.S.a(B.a2.prototype.gak.call(v)).bn1(Math.max(v.gLZ(),e-u)+x),!0)
v.y1=x},
oz(d){return this.aGU(d)},
Lm(d,e,f){var x=this.J$
if(x!=null)return this.a9o(B.aGs(d),x,e,f)
return!1},
fB(d,e){this.asU(y.x.a(d),e)},
au(d,e){var x,w,v=this
if(v.J$!=null&&v.dy.w){x=y.S
switch(B.oG(x.a(B.a2.prototype.gak.call(v)).a,x.a(B.a2.prototype.gak.call(v)).b).a){case 0:x=v.dy.c
w=v.J$
w.toString
w=new B.c(0,x-v.oz(w)-v.gJR())
x=w
break
case 3:x=v.dy.c
w=v.J$
w.toString
w=new B.c(x-v.oz(w)-v.gJR(),0)
x=w
break
case 1:x=v.J$
x.toString
x=new B.c(v.oz(x),0)
break
case 2:x=v.J$
x.toString
x=new B.c(0,v.oz(x))
break
default:x=null}e=e.a9(0,x)
x=v.J$
x.toString
d.eY(x,e)}},
fV(d){this.k0(d)
d.Jy(D.a3j)}}
A.TN.prototype={
d4(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a2.prototype.gak.call(q)),o=q.yR$.e
o.toString
x=y.A
w=x.a(o).c.gvK()
o=p.f
v=p.d
q.bvF(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.a5(w-v,0,u)
s=q.E!=null?Math.abs(o):0
v=Math.min(q.gJR(),u)
r=q.yR$.e
r.toString
r=x.a(r).c.gLZ()
x=t>0?-p.z+t:t
q.dy=E.lz(x,!0,null,t,w+s,r,v,o,w,null)},
oz(d){return 0},
hA(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cz(v)
w=B.hp(x,g==null?e.gmY():g)}else w=g
x=y.S
switch(B.oG(x.a(B.a2.prototype.gak.call(v)).a,x.a(B.a2.prototype.gak.call(v)).b).a){case 0:x=A.c2a(w,v.gJR(),-1/0,1/0,-1/0)
break
case 3:x=A.c2a(w,1/0,-1/0,v.gJR(),-1/0)
break
case 1:x=A.c2a(w,1/0,0,1/0,-1/0)
break
case 2:x=A.c2a(w,1/0,-1/0,1/0,0)
break
default:x=null}v.Fu(d,v,f,x)},
wz(){return this.hA(D.cb,null,D.a2,null)},
qT(d){return this.hA(D.cb,null,D.a2,d)},
u0(d,e,f){return this.hA(d,null,e,f)},
qU(d,e){return this.hA(D.cb,d,D.a2,e)}}
A.awr.prototype={
b4(d){var x
this.fE(d)
x=this.J$
if(x!=null)x.b4(d)},
aT(){this.fu()
var x=this.J$
if(x!=null)x.aT()}}
A.aws.prototype={}
A.aiG.prototype={
ga_W(){return null},
ga_K(){return null}}
A.UU.prototype={
u(d){return new A.aya(this.c,!1,null)}}
A.YV.prototype={
X(){return new A.YW()}}
A.YW.prototype={
bz(){var x,w=this
w.cH()
x=w.d
if(x!=null)x.dy.K(w.ga3n())
x=w.c
x.toString
x=B.lx(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.a6(w.ga3n())},
l(){var x=this.d
if(x!=null)x.dy.K(this.ga3n())
this.a3()},
b1j(){var x,w=this.c.yT(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.af=v.k4
if(!x){v=w.eF
if(v!=null)v.aW()}}else if(w!=null)w.bD4(v.k4)},
u(d){return this.a.c}}
A.ay8.prototype={
gaC(){return y.j.a(B.cf.prototype.gaC.call(this))},
hR(d,e){this.u6(d,e)
y.j.a(B.cf.prototype.gaC.call(this)).yR$=this},
p9(){y.j.a(B.cf.prototype.gaC.call(this)).yR$=null
this.a0b()},
eT(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.r0(d)
x=d.c
w=t.c
if(x!==w)t=B.a6(x)!==B.a6(w)||x.Fd(w)
else t=!1
if(t){v=y.j.a(B.cf.prototype.gaC.call(u))
u.apH(x,v.bt,v.bH)
v.aq()}},
m8(){this.P0()
y.j.a(B.cf.prototype.gaC.call(this)).aq()},
apH(d,e,f){var x=this,w=d.ats(x,e,f),v=x.p2
x.p2=x.hm(v,x.p1?new A.YV(w,null):w,null)},
bhf(d,e){this.f.Cw(this,new A.bT3(this,d,e))},
lf(d){this.p2=null
this.mj(d)},
mR(d,e){y.j.a(B.cf.prototype.gaC.call(this)).sc9(d)},
mX(d,e,f){},
nR(d,e){y.j.a(B.cf.prototype.gaC.call(this)).sc9(null)},
dB(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.Lj.prototype={
dU(){return new A.ay8(this.d,this,D.bO)}}
A.a0P.prototype={
gLZ(){var x=this.yR$.e
x.toString
return y.A.a(x).c.gLZ()},
gvK(){var x=this.yR$.e
x.toString
return y.A.a(x).c.gvK()},
aAn(d,e){this.yR$.bhf(d,e)}}
A.aya.prototype={
bx(d){var x=this.c,w=x.ga_W()
x.ga_K()
w=new A.awt(null,w,null,B.b8(y.v))
w.bp()
w.sc9(null)
return w},
bI(d,e){var x=this.c
e.E=x.ga_W()
x.ga_K()}}
A.awt.prototype={}
A.aBC.prototype={}
var z=a.updateTypes(["~()","~(aL<q,@>)","~(nq)","~({curve:i8,descendant:a2?,duration:aN,rect:F?})"])
A.c3v.prototype={
$0(){return this.a},
$S:41}
A.c3w.prototype={
$0(){return this.a.a},
$S:65}
A.c3x.prototype={
$0(){return this.a},
$S:41}
A.c0i.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.b_x.prototype={
$1(d){return B.dJ().$1("notification socket: "+B.m(d))},
$S:99}
A.b_y.prototype={
$1(d){var x,w=!1
if(d===D.cu){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.ir(!0)},
$S:351}
A.b_I.prototype={
$1(d){return d.a!==this.a.a},
$S:43}
A.b_J.prototype={
$1(d){return!d.f},
$S:43}
A.b_M.prototype={
$1(d){return!d.f},
$S:43}
A.b_L.prototype={
$1(d){return!d.f},
$S:43}
A.b_K.prototype={
$1(d){return!d.f},
$S:43}
A.b_A.prototype={
$1(d){return d.a!==this.a.a},
$S:43}
A.b_B.prototype={
$1(d){return!d.f},
$S:43}
A.b_C.prototype={
$1(d){return!d.f},
$S:43}
A.b_F.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:43}
A.b_G.prototype={
$1(d){return!d.f},
$S:43}
A.b_H.prototype={
$1(d){return!d.f},
$S:43}
A.b_D.prototype={
$1(d){return!d.f},
$S:43}
A.b_E.prototype={
$1(d){return!d.f},
$S:43}
A.b_z.prototype={
$1(d){return!d.f},
$S:43}
A.b3V.prototype={
$1(d){this.a.aAn(this.b,this.c)},
$S:z+2}
A.c7O.prototype={
$0(){var x=this.a,w=x.S,v=x.cv
v===$&&B.d()
v=v.b.ac(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cv
x.S=w.b.ac(w.a.gk())
x.y2=!0
x.a0a()},
$S:0}
A.bT3.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.apH(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.a4r.prototype
x.aKr=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cm8","cy1",0)
var t
w(t=A.Sf.prototype,"gbtT","btU",1)
v(t,"ge3","l",0)
u(A.TN.prototype,"gu_",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["hA","wz","qT","u0","qU"],3,0,0)
v(A.YW.prototype,"ga3n","b1j",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.iP,[A.c3v,A.c3w,A.c3x,A.c7O,A.bT3])
u(A.c0i,B.jB)
u(A.atB,B.hP)
u(A.Sf,A.atB)
v(B.fR,[A.b_x,A.b_y,A.b_I,A.b_J,A.b_M,A.b_L,A.b_K,A.b_A,A.b_B,A.b_C,A.b_F,A.b_G,A.b_H,A.b_D,A.b_E,A.b_z,A.b3V])
v(B.Y,[A.ue,A.UQ,A.YV])
v(B.W,[A.a4r,A.aBN,A.YW])
u(A.av7,A.a4r)
u(A.asq,B.lZ)
u(A.a1C,B.jo)
v(B.a7,[A.aiG,A.b0A,A.a0P])
u(A.bT2,A.aiG)
u(A.ay0,A.aBN)
u(A.awr,E.e3)
u(A.aws,A.awr)
u(A.ahd,A.aws)
u(A.TN,A.ahd)
u(A.UU,B.H)
u(A.ay8,B.cf)
u(A.Lj,B.bc)
u(A.aya,A.Lj)
u(A.aBC,A.TN)
u(A.awt,A.aBC)
x(A.atB,B.ev)
w(A.a4r,B.bS)
w(A.aBN,B.ff)
w(A.awr,B.bH)
x(A.aws,E.TM)
x(A.aBC,A.a0P)})()
B.iH(b.typeUniverse,JSON.parse('{"Sf":{"aq":[],"ev":[]},"ue":{"Y":[],"f":[]},"av7":{"W":["ue"]},"asq":{"aq":[]},"UQ":{"Y":[],"f":[]},"ay0":{"W":["UQ"]},"czt":{"e3":[],"bH":["a3"],"a2":[],"bg":[]},"ahd":{"e3":[],"bH":["a3"],"a2":[],"bg":[]},"TN":{"e3":[],"bH":["a3"],"a2":[],"bg":[]},"YV":{"Y":[],"f":[]},"UU":{"H":[],"f":[]},"YW":{"W":["YV"]},"ay8":{"cf":[],"bW":[],"w":[]},"Lj":{"bc":[],"f":[]},"aya":{"Lj":[],"bc":[],"f":[]},"awt":{"a0P":[],"e3":[],"bH":["a3"],"a2":[],"bg":[]}}'))
var y=(function rtii(){var x=B.ae
return{I:x("k5"),v:x("h6"),e:x("A<k5>"),O:x("A<b>"),d:x("A<kw<@>>"),s:x("A<q>"),t:x("aY<q,@>"),P:x("aL<q,@>"),f:x("aL<@,@>"),w:x("hc"),x:x("a3"),y:x("czt"),S:x("nq"),N:x("q"),_:x("aw<k5>"),j:x("a0P"),A:x("Lj"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a3t=new G.cE(54,54,27,null)
C.aJv=new B.aN(115e4)
C.JU=new B.C(14,10,14,0)
C.K9=new B.C(16,6,16,0)
C.aMD=new B.C(16,8,16,6)
C.aNx=new B.C(9,4.5,9,4.5)
C.aNM=new B.C(5,0,5,0)
C.aRF=new B.a9(61974,"MaterialIcons",!1)
C.ob=new B.a9(61495,"MaterialIcons",!1)
C.LH=new B.a9(63024,"MaterialIcons",!1)
C.aSf=new B.a9(63268,"MaterialIcons",!1)
C.t3=new B.a9(983079,"MaterialIcons",!1)
C.LZ=new B.a9(983082,"MaterialIcons",!1)
C.LN=new B.a9(63239,"MaterialIcons",!1)
C.bd7=x(["actor","fromUser","user","sender"],y.s)
C.AX=x([],y.e)
C.bhp=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.br0={room:0,post:1}
C.bnz=new B.aR(C.br0,["roomId","postId"],B.ae("aR<q,q>"))
C.aL_=new B.C(11,11,11,11)
C.buS=new A.b0A(1/0)
C.a41=new B.bu(3.5,null,null,null)
C.pi=new B.bu(4.5,null,null,null)
C.a6Z=new A.a1C(0,"small")
C.c6M=new A.a1C(1,"medium")
C.c6N=new A.a1C(2,"large")})();(function staticFields(){$.Sg=null})()};
(a=>{a["Ar8dy/oDw47mWE8bRO5Xr5pu8Mk="]=a.current})($__dart_deferred_initializers__);