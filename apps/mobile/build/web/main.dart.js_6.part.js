((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
dbo(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aN8(d.h(0,"notification")),h=i.gd7(i)?i:d,g=B.h1(A.aN8(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.brG[x]
v=A.iU(h.h(0,w))
if(v!=null&&!g.aP(w))g.p(0,w,v)}for(u=C.by4.ghN(),u=u.gaq(u);u.B();){t=u.gX()
s=A.iU(A.aN8(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d4(t.b,new A.cmm(s))}r=j.a=A.d6B(h,C.bnb)
if(r.gae(r))j.a=A.aN8(g.h(0,"actor"))
u=j.a
if(u.gd7(u)){g.d4("actor",new A.cmn(j))
q=A.iU(j.a.h(0,"id"))
if(q==null)q=A.iU(j.a.h(0,"userId"))
if(q!=null)g.d4("actorId",new A.cmo(q))}u=A.iU(h.h(0,"type"))
if(u==null)u=A.iU(h.h(0,"event"))
if(u==null)u=A.iU(h.h(0,"kind"))
if(u==null)u=A.iU(h.h(0,"notificationType"))
if(u==null)u=A.iU(g.h(0,"type"))
p=A.dby(u==null?A.iU(g.h(0,"event")):u)
u=A.iU(j.a.h(0,k))
if(u==null)u=A.iU(j.a.h(0,"name"))
o=u==null?A.iU(j.a.h(0,"username")):u
if(o==null)o=A.iU(g.h(0,k))
u=A.iU(h.h(0,"title"))
n=u==null?A.iU(h.h(0,"heading")):u
if(n==null)n=A.d9z(p,o)
u=A.iU(h.h(0,"body"))
if(u==null)u=A.iU(h.h(0,"message"))
if(u==null)u=A.iU(h.h(0,"text"))
m=u==null?A.iU(h.h(0,"content")):u
if(m==null)m=A.d9y(p,o)
u=A.ct4(h.h(0,"createdAt"))
if(u==null)u=A.ct4(h.h(0,"created_at"))
l=u==null?A.ct4(h.h(0,"timestamp")):u
if(l==null)l=new B.b8(Date.now(),0,!1)
u=A.iU(h.h(0,"id"))
if(u==null)u=A.iU(h.h(0,"notificationId"))
s=u==null?A.iU(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kU(u)
if(!(t.q(u,!0)||t.q(u,1)||t.q(u,"true")||t.q(u,"1"))){u=h.h(0,"isRead")
t=J.kU(u)
u=t.q(u,!0)||t.q(u,1)||t.q(u,"true")||t.q(u,"1")}else u=!0
return new B.kY(s,p,n,m,g,u,l)},
dby(d){var x,w="like",v="comment",u="room_live",t=D.e.P(d==null?"":d)
t=B.ki(t.toLowerCase(),":","_")
t=B.ki(t,"-","_")
x=B.ki(t," ","_")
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
default:if(D.e.bU(x,"follow_"))return"follow"
if(D.e.bU(x,w))return w
if(D.e.bU(x,v))return v
if(D.e.bU(x,"room_")||D.e.A(x,"live"))return u
return x}},
d9z(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
d9y(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aN8(d){if(y.P.b(d))return d
if(y.f.b(d))return d.d2(0,new A.cij(),y.N,y.z)
return B.C(y.N,y.z)},
d6B(d,e){var x,w
for(x=0;x<4;++x){w=A.aN8(d.h(0,e[x]))
if(w.gd7(w))return w}return B.C(y.N,y.z)},
iU(d){var x
if(typeof d=="string"){x=D.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
ct4(d){var x,w,v
if(d==null)return null
if(d instanceof B.b8)return d
if(typeof d=="number")return new B.b8(B.hR(D.c.ai(d),0,!0),0,!0).jG()
x=B.m(d)
w=B.dE(x,null)
if(w!=null&&x.length>=10)return new B.b8(B.hR(w,0,!0),0,!0).jG()
v=B.mZ(x)
return v==null?null:v.jG()},
cmm:function cmm(d){this.a=d},
cmn:function cmn(d){this.a=d},
cmo:function cmo(d){this.a=d},
cij:function cij(){},
cAW(d,e){var x,w=$.Yf,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a8f()
v=B.a([],y.d)
x=new A.Ye(d,e,d.e,v,C.Cs,$.ap())
x.bcW()
return $.Yf=x},
cYj(){var x=$.Yf
$.Yf=null
if(x==null||x.as)return
x.a8f()
x.e=C.Cs
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
Ye:function Ye(d,e,f,g,h,i){var _=this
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
be8:function be8(){},
be9:function be9(d){this.a=d},
bej:function bej(d){this.a=d},
bek:function bek(){},
ben:function ben(){},
bem:function bem(){},
bel:function bel(){},
beb:function beb(d){this.a=d},
bec:function bec(){},
bed:function bed(){},
beg:function beg(d){this.a=d},
beh:function beh(){},
bei:function bei(){},
bee:function bee(){},
bef:function bef(){},
bea:function bea(){},
aCC:function aCC(){},
we:function we(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aEn:function aEn(d,e){var _=this
_.d=$
_.bQ$=d
_.a1$=e
_.c=_.a=null},
aBh:function aBh(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
aaM:function aaM(){},
boU(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a0_(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a7Y:function a7Y(d,e){this.a=d
this.b=e},
c9Z:function c9Z(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
a0_:function a0_(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
aIp:function aIp(d,e){var _=this
_.f=_.e=_.d=null
_.aM$=d
_.b2$=e
_.c=_.a=null},
aMH:function aMH(){},
cks(d,e,f,g,h){return d==null?null:d.i2(new B.E(f,h,g,e))},
bfs:function bfs(d){this.a=d},
aor:function aor(){},
bju:function bju(d,e,f){this.a=d
this.b=e
this.c=f},
ZU:function ZU(){},
crh:function crh(d){this.a=d},
aFN:function aFN(){},
aFO:function aFO(){},
aq2:function aq2(){},
a03:function a03(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
a4h:function a4h(d,e){this.c=d
this.a=e},
a4i:function a4i(){this.c=this.a=this.d=null},
aIx:function aIx(d,e,f){var _=this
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
ca_:function ca_(d,e,f){this.a=d
this.b=e
this.c=f},
R0:function R0(){},
a79:function a79(){},
aIz:function aIz(d,e,f){this.c=d
this.d=e
this.a=f},
aFP:function aFP(d,e,f,g){var _=this
_.AZ$=d
_.y1=$
_.y2=!0
_.bj=0
_.bL=!1
_.H=e
_.N$=f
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
aMw:function aMw(){},
aq1(d,e){return new E.a02(new E.tW(d,e,!0,!0,!0,0,E.RU(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.Ye.prototype={
bcW(){var x,w,v=this
v.at=!1
$.Nu.F(0,A.cJi())
x=v.d
w=v.b
x.push(w.c1("notification:new").rK(v.gbE6(),new A.be8()))
x.push(w.gRZ().aZ(new A.be9(v)))
$.au.bW$.push(v)
v.iZ(!0)},
pX(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.eX)x.iZ(!0)},
bE7(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.dbo(d)
w=B.a([x],y.e)
t=r.e
J.ik(w,new B.as(t,new A.bej(x),B.aj(t).i("as<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cwG(w,0,200)
r.f=new B.as(w,new A.bek(),B.eU(w).i("as<1>")).gT(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.J(s)
u=B.bx(s)
B.dV().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
iZ(d){return this.bKn(d)},
ag_(){return this.iZ(!1)},
bKn(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
var $async$iZ=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||s.at){x=1
break}o=s.c
n=!1
if(o!=null)if(o.length!==0){n=s.a.e
n=(n==null?"":n).length===0||n!==o}if(n){x=1
break}if(!d){s.x=s.e.length===0
s.ax=null
s.a_()}u=4
x=7
return B.c(s.a.bHf(30),$async$iZ)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.as(n,new A.ben(),B.aj(n).i("as<1>")).gT(0)
s.x=!1
s.ax=null
s.a_()
u=2
x=6
break
case 4:u=3
k=t.pop()
n=B.J(k)
if(n instanceof B.aG){q=n
if(s.as){x=1
break}s.x=!1
s.ax=q
s.a_()}else{p=n
if(s.as){x=1
break}s.x=!1
s.ax=p
s.a_()}x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$iZ,w)},
a0B(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a0B=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.Pf(s.r,30),$async$a0B)
case 7:r=e
if(s.as){x=1
break}p=B.Z(s.e,y.I)
q=p
J.ik(q,r.a)
s.e=q
s.r=r.b
q=r.b
s.w=q!=null&&q.length!==0
s.y=!1
s.a_()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(s.as){x=1
break}s.y=!1
s.a_()
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a0B,w)},
Gb(d){return this.bGH(d)},
bGH(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$Gb=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.S)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kY(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.as(q,new A.bem(),y._).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.bGE(B.a([n],y.s)),$async$Gb)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.J(i)
B.dV().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Gb,w)},
a0F(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a0F=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.S)(o),++m){l=o[m]
p.push(new B.kY(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.c(r.a.bGD(!0),$async$a0F)
case 7:$.nM().abV()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.as(p,new A.bel(),B.eU(p).i("as<1>")).gT(0)}throw j
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$a0F,w)},
ZJ(d){return this.bB0(d)},
bB0(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$ZJ=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.beb(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.bec(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.eD("DELETE","/api/v1/notifications/"+d.a),$async$ZJ)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bed(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$ZJ,w)},
ZL(d){return this.bB1(d)},
bB1(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$ZL=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.beg(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.beh(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
p=B.Z(d,B.v(d).c)
x=7
return B.c(s.a.bAZ(p),$async$ZL)
case 7:if(s.f===0)$.nM().abV()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bei(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$ZL,w)},
ZK(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$ZK=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.aj(p).i("as<1>")
o=B.Z(new B.as(p,new A.bee(),o),o.i("T.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bB_(!0),$async$ZK)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bef(),B.eU(o).i("as<1>")).gT(0)}throw m
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$ZK,w)},
ZH(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$ZH=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.Cs
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bAY(!0),$async$ZH)
case 7:$.nM().abV()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bea(),B.eU(o).i("as<1>")).gT(0)}throw n
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$ZH,w)},
a8f(){var x,w,v
this.at=!0
$.Nu.I(0,A.cJi())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.S)(x),++v)x[v].U()
D.d.a0(x)
$.au.kl(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a8f()
if($.Yf===x)$.Yf=null
x.eV()}}
A.aCC.prototype={}
A.we.prototype={
Z(){return new A.aEn(null,null)}}
A.aEn.prototype={
geL(){var x,w=this,v=w.d
if(v===$){x=B.bv(null,C.aSv,null,1,null,w)
w.d!==$&&B.at()
w.d=x
v=x}return v},
ab(){this.af()
this.a.toString
this.geL().kF(!0)},
bJ(){this.cY()
this.ue()},
aS(d){this.b4(d)
this.a.toString},
ue(){var x,w,v=this,u=v.c
u.toString
x=B.jM(u)
v.a.toString
if(x){u=v.geL()
w=u.r
if(w!=null&&w.a!=null)u.aI()}else{u=v.geL()
w=u.r
if(!(w!=null&&w.a!=null))u.kF(!0)}},
l(){this.geL().l()
this.aSj()},
v(d){var x=null,w=this.a.c,v=w*2.4,u=B.jM(d),t=u?x:this.geL()
return new B.cf(B.aF(B.ca(x,x,!1,x,new A.aBh(t,w,this.a.d,t),D.a4,!1),v,v),x)}}
A.aBh.prototype={
av(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.e()
x=s}if(x==null)x=1
w=new B.d(e.a*0.5,e.b*0.5)
v=e.geC()*0.5
$.I()
s=B.q()
u=this.d
s.sO(new B.d0(D.z,0.5,D.l,t,0,B.a([u.j(0.24+0.3*x),u.j(0)],y.O),t,t).aJ(B.cx(w,v)))
d.a5(w,v,s)
s=B.q()
s.r=u.gk()
d.a5(w,this.c*0.5*(0.92+0.08*x),s)},
bY(d){return d.c!==this.c||!d.d.q(0,this.d)||d.b!=this.b}}
A.aaM.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc4())
x.a1$=null
x.a4()},
b8(){this.bi()
this.bh()
this.c5()}}
A.a7Y.prototype={
R(){return"_SliverAppVariant."+this.b}}
A.c9Z.prototype={
gP6(){return this.dx},
gxK(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
azt(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gxK()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gxK()-x
v=u}t=o.p3
A:{if(C.ab_===t){u=o.c
break A}if(C.cl8===t||C.cl9===t){u=v?1:0
u=B.JR(o.c,F.zz,D.e2,u)
break A}u=n}s=o.gxK()
r=Math.max(x,o.gxK()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bL(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a6,n):p
p=v?o.w:0
return B.cz8(E.fM(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
HZ(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.q(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cH(this)+"(topPadding: "+D.c.aU(this.dy,1)+", bottomHeight: "+D.c.aU(this.k4,1)+", ...)"},
ga46(){return this.ry},
ga3T(){return this.to}}
A.a0_.prototype={
Z(){return new A.aIp(null,null)}}
A.aIp.prototype={
bug(){this.a.toString
var x=this.d=null
this.f=D.p7.o3(!1,!1)?C.bFZ:x},
bui(){this.a.toString
this.e=null},
ab(){this.af()
this.bug()
this.bui()},
aS(d){this.b4(d)
this.a.toString},
v(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aH(a2,D.c5,a0).w.r.b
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
a0=B.aH(a2,d,a0).w
e.a.toString
f=p==null?d:p.d.b
if(f==null)f=0
return B.am1(new A.a03(new A.c9Z(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.ab_,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aMH.prototype={
b8(){this.bi()
this.bh()
this.hd()},
l(){var x=this,w=x.b2$
if(w!=null)w.M(x.gh1())
x.b2$=null
x.a4()}}
A.bfs.prototype={}
A.aor.prototype={
gMX(){var x,w=this
if(w.N$==null)return 0
switch(B.cG(y.S.a(B.a7.prototype.gan.call(w)).a).a){case 1:x=w.N$.gJ().b
break
case 0:x=w.N$.gJ().a
break
default:x=null}return x},
aGS(d,e){},
au(){this.y2=!0
this.a4j()},
bFW(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bj!==u||v.bL!==f){v.OF(new A.bju(v,u,f),y.S)
v.bj=u
v.bL=f
v.y2=!1}x=v.H!=null&&y.S.a(B.a7.prototype.gan.call(v)).d===0?0+Math.abs(y.S.a(B.a7.prototype.gan.call(v)).f):0
w=v.N$
if(w!=null)w.e7(y.S.a(B.a7.prototype.gan.call(v)).bwK(Math.max(v.gP6(),e-u)+x),!0)
v.y1=x},
pO(d){return this.aOI(d)},
Ot(d,e,f){var x=this.N$
if(x!=null)return this.ae7(B.aRZ(d),x,e,f)
return!1},
h4(d,e){this.ayT(y.x.a(d),e)},
av(d,e){var x,w,v=this
if(v.N$!=null&&v.dy.w){x=y.S
switch(B.q1(x.a(B.a7.prototype.gan.call(v)).a,x.a(B.a7.prototype.gan.call(v)).b).a){case 0:x=v.dy.c
w=v.N$
w.toString
w=new B.d(0,x-v.pO(w)-v.gMX())
x=w
break
case 3:x=v.dy.c
w=v.N$
w.toString
w=new B.d(x-v.pO(w)-v.gMX(),0)
x=w
break
case 1:x=v.N$
x.toString
x=new B.d(v.pO(x),0)
break
case 2:x=v.N$
x.toString
x=new B.d(0,v.pO(x))
break
default:x=null}e=e.a8(0,x)
x=v.N$
x.toString
d.fo(x,e)}},
hp(d){this.kM(d)
d.MD(D.a75)}}
A.ZU.prototype={
di(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a7.prototype.gan.call(q)),o=q.AZ$.e
o.toString
x=y.A
w=x.a(o).c.gxK()
o=p.f
v=p.d
q.bFW(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.ab(w-v,0,u)
s=q.H!=null?Math.abs(o):0
v=Math.min(q.gMX(),u)
r=q.AZ$.e
r.toString
r=x.a(r).c.gP6()
x=t>0?-p.z+t:t
q.dy=E.mx(x,!0,null,t,w+s,r,v,o,w,null)},
pO(d){return 0},
i9(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cN(v)
w=B.hV(x,g==null?e.gnW():g)}else w=g
x=y.S
switch(B.q1(x.a(B.a7.prototype.gan.call(v)).a,x.a(B.a7.prototype.gan.call(v)).b).a){case 0:x=A.cks(w,v.gMX(),-1/0,1/0,-1/0)
break
case 3:x=A.cks(w,1/0,-1/0,v.gMX(),-1/0)
break
case 1:x=A.cks(w,1/0,0,1/0,-1/0)
break
case 2:x=A.cks(w,1/0,-1/0,1/0,0)
break
default:x=null}v.Ic(d,v,f,x)},
yD(){return this.i9(D.cg,null,D.a3,null)},
tu(d){return this.i9(D.cg,null,D.a3,d)},
vK(d,e,f){return this.i9(d,null,e,f)},
tv(d,e){return this.i9(D.cg,d,D.a3,e)}}
A.aFN.prototype={
ba(d){var x
this.ha(d)
x=this.N$
if(x!=null)x.ba(d)},
b1(){this.fZ()
var x=this.N$
if(x!=null)x.b1()}}
A.aFO.prototype={}
A.aq2.prototype={
ga46(){return null},
ga3T(){return null}}
A.a03.prototype={
v(d){return new A.aIz(this.c,!1,null)}}
A.a4h.prototype={
Z(){return new A.a4i()}}
A.a4i.prototype={
bJ(){var x,w=this
w.cY()
x=w.d
if(x!=null)x.dy.M(w.ga7E())
x=w.c
x.toString
x=B.mv(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.ac(w.ga7E())},
l(){var x=this.d
if(x!=null)x.dy.M(this.ga7E())
this.a4()},
ba2(){var x,w=this.c.B_(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.ak=v.k4
if(!x){v=w.eX
if(v!=null)v.aI()}}else if(w!=null)w.bOm(v.k4)},
v(d){return this.a.c}}
A.aIx.prototype={
gaD(){return y.j.a(B.cv.prototype.gaD.call(this))},
iu(d,e){this.vQ(d,e)
y.j.a(B.cv.prototype.gaD.call(this)).AZ$=this},
qr(){y.j.a(B.cv.prototype.gaD.call(this)).AZ$=null
this.a4k()},
fk(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.tC(d)
x=d.c
w=t.c
if(x!==w)t=B.O(x)!==B.O(w)||x.HZ(w)
else t=!1
if(t){v=y.j.a(B.cv.prototype.gaD.call(u))
u.avz(x,v.bj,v.bL)
v.au()}},
mZ(){this.Sm()
y.j.a(B.cv.prototype.gaD.call(this)).au()},
avz(d,e,f){var x=this,w=d.azt(x,e,f),v=x.p2
x.p2=x.hR(v,x.p1?new A.a4h(w,null):w,null)},
bqL(d,e){this.f.EW(this,new A.ca_(this,d,e))},
m4(d){this.p2=null
this.nc(d)},
nO(d,e){y.j.a(B.cv.prototype.gaD.call(this)).scl(d)},
nV(d,e,f){},
oX(d,e){y.j.a(B.cv.prototype.gaD.call(this)).scl(null)},
dP(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.R0.prototype={
ed(){return new A.aIx(this.d,this,D.bR)}}
A.a79.prototype={
gP6(){var x=this.AZ$.e
x.toString
return y.A.a(x).c.gP6()},
gxK(){var x=this.AZ$.e
x.toString
return y.A.a(x).c.gxK()},
aGS(d,e){this.AZ$.bqL(d,e)}}
A.aIz.prototype={
bH(d){var x=this.c,w=x.ga46()
x.ga3T()
w=new A.aFP(null,w,null,B.bg(y.v))
w.bA()
w.scl(null)
return w},
bX(d,e){var x=this.c
e.H=x.ga46()
x.ga3T()}}
A.aFP.prototype={}
A.aMw.prototype={}
var z=a.updateTypes(["~()","~(aN<p,@>)","~(oB)","~({curve:iG,descendant:a7?,duration:aU,rect:E?})"])
A.cmm.prototype={
$0(){return this.a},
$S:41}
A.cmn.prototype={
$0(){return this.a.a},
$S:65}
A.cmo.prototype={
$0(){return this.a},
$S:41}
A.cij.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.be8.prototype={
$1(d){return B.dV().$1("notification socket: "+B.m(d))},
$S:121}
A.be9.prototype={
$1(d){var x,w=!1
if(d===D.cw){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.iZ(!0)},
$S:287}
A.bej.prototype={
$1(d){return d.a!==this.a.a},
$S:44}
A.bek.prototype={
$1(d){return!d.f},
$S:44}
A.ben.prototype={
$1(d){return!d.f},
$S:44}
A.bem.prototype={
$1(d){return!d.f},
$S:44}
A.bel.prototype={
$1(d){return!d.f},
$S:44}
A.beb.prototype={
$1(d){return d.a!==this.a.a},
$S:44}
A.bec.prototype={
$1(d){return!d.f},
$S:44}
A.bed.prototype={
$1(d){return!d.f},
$S:44}
A.beg.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:44}
A.beh.prototype={
$1(d){return!d.f},
$S:44}
A.bei.prototype={
$1(d){return!d.f},
$S:44}
A.bee.prototype={
$1(d){return!d.f},
$S:44}
A.bef.prototype={
$1(d){return!d.f},
$S:44}
A.bea.prototype={
$1(d){return!d.f},
$S:44}
A.bju.prototype={
$1(d){this.a.aGS(this.b,this.c)},
$S:z+2}
A.crh.prototype={
$0(){var x=this.a,w=x.V,v=x.cK
v===$&&B.e()
v=v.b.aa(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cK
x.V=w.b.aa(w.a.gk())
x.y2=!0
x.a4j()},
$S:0}
A.ca_.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.avz(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.aaM.prototype
x.aSj=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cJi","cYj",0)
var t
w(t=A.Ye.prototype,"gbE6","bE7",1)
v(t,"gee","l",0)
u(A.ZU.prototype,"gvJ",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["i9","yD","tu","vK","tv"],3,0,0)
v(A.a4i.prototype,"ga7E","ba2",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.jr,[A.cmm,A.cmn,A.cmo,A.crh,A.ca_])
u(A.cij,B.ko)
u(A.aCC,B.im)
u(A.Ye,A.aCC)
v(B.hh,[A.be8,A.be9,A.bej,A.bek,A.ben,A.bem,A.bel,A.beb,A.bec,A.bed,A.beg,A.beh,A.bei,A.bee,A.bef,A.bea,A.bju])
v(B.a1,[A.we,A.a0_,A.a4h])
v(B.a_,[A.aaM,A.aMH,A.a4i])
u(A.aEn,A.aaM)
u(A.aBh,B.mX)
u(A.a7Y,B.kb)
v(B.a8,[A.aq2,A.bfs,A.a79])
u(A.c9Z,A.aq2)
u(A.aIp,A.aMH)
u(A.aFN,E.el)
u(A.aFO,A.aFN)
u(A.aor,A.aFO)
u(A.ZU,A.aor)
u(A.a03,B.K)
u(A.aIx,B.cv)
u(A.R0,B.bh)
u(A.aIz,A.R0)
u(A.aMw,A.ZU)
u(A.aFP,A.aMw)
x(A.aCC,B.eG)
w(A.aaM,B.c7)
w(A.aMH,B.fz)
w(A.aFN,B.bS)
x(A.aFO,E.ZT)
x(A.aMw,A.a79)})()
B.jh(b.typeUniverse,JSON.parse('{"Ye":{"ar":[],"eG":[]},"we":{"a1":[],"l":[]},"aEn":{"a_":["we"]},"aBh":{"ar":[]},"a0_":{"a1":[],"l":[]},"aIp":{"a_":["a0_"]},"d_9":{"el":[],"bS":["a9"],"a7":[],"bo":[]},"aor":{"el":[],"bS":["a9"],"a7":[],"bo":[]},"ZU":{"el":[],"bS":["a9"],"a7":[],"bo":[]},"a4h":{"a1":[],"l":[]},"a03":{"K":[],"l":[]},"a4i":{"a_":["a4h"]},"aIx":{"cv":[],"cb":[],"A":[]},"R0":{"bh":[],"l":[]},"aIz":{"R0":[],"bh":[],"l":[]},"aFP":{"a79":[],"el":[],"bS":["a9"],"a7":[],"bo":[]}}'))
var y=(function rtii(){var x=B.N
return{I:x("kY"),v:x("hA"),e:x("w<kY>"),O:x("w<b>"),d:x("w<jC<@>>"),s:x("w<p>"),t:x("aY<p,@>"),P:x("aN<p,@>"),f:x("aN<@,@>"),w:x("hH"),x:x("a9"),y:x("d_9"),S:x("oB"),N:x("p"),_:x("as<kY>"),j:x("a79"),A:x("R0"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a7f=new G.cQ(54,54,27,null)
C.aSv=new B.aU(115e4)
C.N5=new B.D(14,10,14,0)
C.Nl=new B.D(16,6,16,0)
C.aVD=new B.D(16,8,16,6)
C.aWx=new B.D(9,4.5,9,4.5)
C.aWM=new B.D(5,0,5,0)
C.b05=new B.ad(61974,"MaterialIcons",!1)
C.oW=new B.ad(61495,"MaterialIcons",!1)
C.OU=new B.ad(63024,"MaterialIcons",!1)
C.b0G=new B.ad(63268,"MaterialIcons",!1)
C.uc=new B.ad(983079,"MaterialIcons",!1)
C.Pc=new B.ad(983082,"MaterialIcons",!1)
C.P_=new B.ad(63239,"MaterialIcons",!1)
C.bnb=x(["actor","fromUser","user","sender"],y.s)
C.Cs=x([],y.e)
C.brG=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bBx={room:0,post:1}
C.by4=new B.aX(C.bBx,["roomId","postId"],B.N("aX<p,p>"))
C.aU_=new B.D(11,11,11,11)
C.bFZ=new A.bfs(1/0)
C.a7S=new B.bG(3.5,null,null,null)
C.q8=new B.bG(4.5,null,null,null)
C.ab_=new A.a7Y(0,"small")
C.cl8=new A.a7Y(1,"medium")
C.cl9=new A.a7Y(2,"large")})();(function staticFields(){$.Yf=null})()};
(a=>{a["Kl0y+r1BgFGpli4qqrLsNTZVTyo="]=a.current})($__dart_deferred_initializers__);