((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,F,E,G,A={
daU(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aN5(d.h(0,"notification")),h=i.gd7(i)?i:d,g=B.h1(A.aN5(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.bry[x]
v=A.iU(h.h(0,w))
if(v!=null&&!g.aO(w))g.q(0,w,v)}for(u=C.bxX.ghN(),u=u.gaq(u);u.B();){t=u.gX()
s=A.iU(A.aN5(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.d4(t.b,new A.clP(s))}r=j.a=A.d65(h,C.bn4)
if(r.gae(r))j.a=A.aN5(g.h(0,"actor"))
u=j.a
if(u.gd7(u)){g.d4("actor",new A.clQ(j))
q=A.iU(j.a.h(0,"id"))
if(q==null)q=A.iU(j.a.h(0,"userId"))
if(q!=null)g.d4("actorId",new A.clR(q))}u=A.iU(h.h(0,"type"))
if(u==null)u=A.iU(h.h(0,"event"))
if(u==null)u=A.iU(h.h(0,"kind"))
if(u==null)u=A.iU(h.h(0,"notificationType"))
if(u==null)u=A.iU(g.h(0,"type"))
p=A.db3(u==null?A.iU(g.h(0,"event")):u)
u=A.iU(j.a.h(0,k))
if(u==null)u=A.iU(j.a.h(0,"name"))
o=u==null?A.iU(j.a.h(0,"username")):u
if(o==null)o=A.iU(g.h(0,k))
u=A.iU(h.h(0,"title"))
n=u==null?A.iU(h.h(0,"heading")):u
if(n==null)n=A.d93(p,o)
u=A.iU(h.h(0,"body"))
if(u==null)u=A.iU(h.h(0,"message"))
if(u==null)u=A.iU(h.h(0,"text"))
m=u==null?A.iU(h.h(0,"content")):u
if(m==null)m=A.d92(p,o)
u=A.csx(h.h(0,"createdAt"))
if(u==null)u=A.csx(h.h(0,"created_at"))
l=u==null?A.csx(h.h(0,"timestamp")):u
if(l==null)l=new B.b6(Date.now(),0,!1)
u=A.iU(h.h(0,"id"))
if(u==null)u=A.iU(h.h(0,"notificationId"))
s=u==null?A.iU(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.kU(u)
if(!(t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1"))){u=h.h(0,"isRead")
t=J.kU(u)
u=t.p(u,!0)||t.p(u,1)||t.p(u,"true")||t.p(u,"1")}else u=!0
return new B.kY(s,p,n,m,g,u,l)},
db3(d){var x,w="like",v="comment",u="room_live",t=D.e.P(d==null?"":d)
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
d93(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
d92(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aN5(d){if(y.P.b(d))return d
if(y.f.b(d))return d.d2(0,new A.chM(),y.N,y.z)
return B.C(y.N,y.z)},
d65(d,e){var x,w
for(x=0;x<4;++x){w=A.aN5(d.h(0,e[x]))
if(w.gd7(w))return w}return B.C(y.N,y.z)},
iU(d){var x
if(typeof d=="string"){x=D.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
csx(d){var x,w,v
if(d==null)return null
if(d instanceof B.b6)return d
if(typeof d=="number")return new B.b6(B.hR(D.c.ai(d),0,!0),0,!0).jF()
x=B.m(d)
w=B.dC(x,null)
if(w!=null&&x.length>=10)return new B.b6(B.hR(w,0,!0),0,!0).jF()
v=B.mY(x)
return v==null?null:v.jF()},
clP:function clP(d){this.a=d},
clQ:function clQ(d){this.a=d},
clR:function clR(d){this.a=d},
chM:function chM(){},
cAp(d,e){var x,w=$.Yc,v=w==null
if(!v&&!w.as&&!w.at&&w.a===d&&w.c==d.e)return w
if(!v)w.a7Z()
v=B.a([],y.d)
x=new A.Yb(d,e,d.e,v,C.Cn,$.ap())
x.bcE()
return $.Yc=x},
cXN(){var x=$.Yc
$.Yc=null
if(x==null||x.as)return
x.a7Z()
x.e=C.Cn
x.f=0
x.r=null
x.z=x.y=x.x=x.w=!1
x.ax=null
x.a_()},
Yb:function Yb(d,e,f,g,h,i){var _=this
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
bdK:function bdK(){},
bdL:function bdL(d){this.a=d},
bdV:function bdV(d){this.a=d},
bdW:function bdW(){},
bdZ:function bdZ(){},
bdY:function bdY(){},
bdX:function bdX(){},
bdN:function bdN(d){this.a=d},
bdO:function bdO(){},
bdP:function bdP(){},
bdS:function bdS(d){this.a=d},
bdT:function bdT(){},
bdU:function bdU(){},
bdQ:function bdQ(){},
bdR:function bdR(){},
bdM:function bdM(){},
aCA:function aCA(){},
wc:function wc(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
aEl:function aEl(d,e){var _=this
_.d=$
_.bP$=d
_.a1$=e
_.c=_.a=null},
aBf:function aBf(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
aaH:function aaH(){},
bov(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.a_X(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a7T:function a7T(d,e){this.a=d
this.b=e},
c9r:function c9r(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
a_X:function a_X(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
aIn:function aIn(d,e){var _=this
_.f=_.e=_.d=null
_.aM$=d
_.b2$=e
_.c=_.a=null},
aME:function aME(){},
cjV(d,e,f,g,h){return d==null?null:d.i2(new B.E(f,h,g,e))},
bf3:function bf3(d){this.a=d},
aon:function aon(){},
bj5:function bj5(d,e,f){this.a=d
this.b=e
this.c=f},
ZR:function ZR(){},
cqK:function cqK(d){this.a=d},
aFL:function aFL(){},
aFM:function aFM(){},
aq_:function aq_(){},
a00:function a00(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
a4e:function a4e(d,e){this.c=d
this.a=e},
a4f:function a4f(){this.c=this.a=this.d=null},
aIv:function aIv(d,e,f){var _=this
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
c9s:function c9s(d,e,f){this.a=d
this.b=e
this.c=f},
QV:function QV(){},
a74:function a74(){},
aIx:function aIx(d,e,f){this.c=d
this.d=e
this.a=f},
aFN:function aFN(d,e,f,g){var _=this
_.AW$=d
_.y1=$
_.y2=!0
_.bm=0
_.bQ=!1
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
aMt:function aMt(){},
apZ(d,e){return new E.a0_(new E.tU(d,e,!0,!0,!0,0,E.RP(),null),null)}},C
J=c[1]
B=c[0]
D=c[2]
F=c[38]
E=c[10]
G=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
A.Yb.prototype={
bcE(){var x,w,v=this
v.at=!1
$.No.F(0,A.cIM())
x=v.d
w=v.b
x.push(w.c1("notification:new").rP(v.gbDP(),new A.bdK()))
x.push(w.gRJ().aZ(new A.bdL(v)))
$.av.bX$.push(v)
v.iZ(!0)},
ru(d){var x=this,w=!0
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length===0}if(w)return
if(d===D.fh)x.iZ(!0)},
bDQ(d){var x,w,v,u,t,s,r=this
if(r.as||r.at)return
try{x=A.daU(d)
w=B.a([x],y.e)
t=r.e
J.ik(w,new B.as(t,new A.bdV(x),B.aj(t).i("as<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cw9(w,0,200)
r.f=new B.as(w,new A.bdW(),B.eU(w).i("as<1>")).gT(0)
r.x=!1
r.ax=null
r.a_()}catch(s){v=B.J(s)
u=B.bx(s)
B.dU().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
iZ(d){return this.bK5(d)},
afH(){return this.iZ(!1)},
bK5(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k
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
return B.c(s.a.bGY(30),$async$iZ)
case 7:r=f
if(s.as){x=1
break}n=s.e=r.a
s.r=r.b
m=r.b
s.w=m!=null&&m.length!==0
s.f=new B.as(n,new A.bdZ(),B.aj(n).i("as<1>")).gT(0)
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
a0j(){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$a0j=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.c(s.a.P0(s.r,30),$async$a0j)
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
return B.j($async$a0j,w)},
G7(d){return this.bGp(d)},
bGp(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$G7=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.S)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.kY(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.as(q,new A.bdY(),y._).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.bGm(B.a([n],y.s)),$async$G7)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.J(i)
B.dU().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$G7,w)},
a0n(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$a0n=B.f(function(d,e){if(d===1){t.push(e)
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
return B.c(r.a.bGl(!0),$async$a0n)
case 7:$.nL().abD()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.as(p,new A.bdX(),B.eU(p).i("as<1>")).gT(0)}throw j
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
return B.j($async$a0n,w)},
Zp(d){return this.bAJ(d)},
bAJ(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zp=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.bdN(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.bdO(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
x=7
return B.c(s.a.eC("DELETE","/api/v1/notifications/"+d.a),$async$Zp)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bdP(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zp,w)},
Zr(d){return this.bAK(d)},
bAK(d){var x=0,w=B.k(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$Zr=B.f(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.aj(q).i("as<1>")
p=B.Z(new B.as(q,new A.bdS(d),p),p.i("T.E"))
s.e=p
s.f=new B.as(p,new A.bdT(),B.aj(p).i("as<1>")).gT(0)
s.a_()
u=4
p=B.Z(d,B.v(d).c)
x=7
return B.c(s.a.bAH(p),$async$Zr)
case 7:if(s.f===0)$.nL().abD()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.as(p,new A.bdU(),B.eU(p).i("as<1>")).gT(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.i(v,w)
case 2:return B.h(t.at(-1),w)}})
return B.j($async$Zr,w)},
Zq(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$Zq=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.aj(p).i("as<1>")
o=B.Z(new B.as(p,new A.bdQ(),o),o.i("T.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.c(r.a.bAI(!0),$async$Zq)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bdR(),B.eU(o).i("as<1>")).gT(0)}throw m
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
return B.j($async$Zq,w)},
Zn(){var x=0,w=B.k(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$Zn=B.f(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.Cn
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.c(r.a.bAG(!0),$async$Zn)
case 7:$.nL().abD()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.as(o,new A.bdM(),B.eU(o).i("as<1>")).gT(0)}throw n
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
return B.j($async$Zn,w)},
a7Z(){var x,w,v
this.at=!0
$.No.J(0,A.cIM())
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.S)(x),++v)x[v].U()
D.d.a0(x)
$.av.kD(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.a7Z()
if($.Yc===x)$.Yc=null
x.eU()}}
A.aCA.prototype={}
A.wc.prototype={
Z(){return new A.aEl(null,null)}}
A.aEl.prototype={
geK(){var x,w=this,v=w.d
if(v===$){x=B.bv(null,C.aSo,null,1,null,w)
w.d!==$&&B.at()
w.d=x
v=x}return v},
ab(){this.af()
this.a.toString
this.geK().kE(!0)},
bJ(){this.cY()
this.uc()},
aS(d){this.b4(d)
this.a.toString},
uc(){var x,w,v=this,u=v.c
u.toString
x=B.jM(u)
v.a.toString
if(x){u=v.geK()
w=u.r
if(w!=null&&w.a!=null)u.aI()}else{u=v.geK()
w=u.r
if(!(w!=null&&w.a!=null))u.kE(!0)}},
l(){this.geK().l()
this.aS3()},
v(d){var x=null,w=this.a.c,v=w*2.4,u=B.jM(d),t=u?x:this.geK()
return new B.cf(B.aE(B.ca(x,x,!1,x,new A.aBf(t,w,this.a.d,t),D.a4,!1),v,v),x)}}
A.aBf.prototype={
av(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.e()
x=s}if(x==null)x=1
w=new B.d(e.a*0.5,e.b*0.5)
v=e.geB()*0.5
$.I()
s=B.q()
u=this.d
s.sO(new B.d0(D.z,0.5,D.l,t,0,B.a([u.j(0.24+0.3*x),u.j(0)],y.O),t,t).aJ(B.cz(w,v)))
d.a5(w,v,s)
s=B.q()
s.r=u.gk()
d.a5(w,this.c*0.5*(0.92+0.08*x),s)},
bY(d){return d.c!==this.c||!d.d.p(0,this.d)||d.b!=this.b}}
A.aaH.prototype={
l(){var x=this,w=x.a1$
if(w!=null)w.M(x.gc4())
x.a1$=null
x.a4()},
b8(){this.bi()
this.bh()
this.c5()}}
A.a7T.prototype={
R(){return"_SliverAppVariant."+this.b}}
A.c9r.prototype={
gOS(){return this.dx},
gxE(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
aza(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gxE()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gxE()-x
v=u}t=o.p3
A:{if(C.ab1===t){u=o.c
break A}if(C.cl0===t||C.cl1===t){u=v?1:0
u=B.JL(o.c,F.zu,D.e2,u)
break A}u=n}s=o.gxE()
r=Math.max(x,o.gxE()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bL(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a6,n):p
p=v?o.w:0
return B.cyC(E.fM(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
HT(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.p(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
m(d){return"<optimized out>#"+B.cH(this)+"(topPadding: "+D.c.aU(this.dy,1)+", bottomHeight: "+D.c.aU(this.k4,1)+", ...)"},
ga3Q(){return this.ry},
ga3D(){return this.to}}
A.a_X.prototype={
Z(){return new A.aIn(null,null)}}
A.aIn.prototype={
btX(){this.a.toString
var x=this.d=null
this.f=D.p5.o4(!1,!1)?C.bFR:x},
btZ(){this.a.toString
this.e=null},
ab(){this.af()
this.btX()
this.btZ()},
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
return B.alY(new A.a00(new A.c9r(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.ab1,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aME.prototype={
b8(){this.bi()
this.bh()
this.hc()},
l(){var x=this,w=x.b2$
if(w!=null)w.M(x.gh0())
x.b2$=null
x.a4()}}
A.bf3.prototype={}
A.aon.prototype={
gML(){var x,w=this
if(w.N$==null)return 0
switch(B.cG(y.S.a(B.a6.prototype.gam.call(w)).a).a){case 1:x=w.N$.gI().b
break
case 0:x=w.N$.gI().a
break
default:x=null}return x},
aGy(d,e){},
au(){this.y2=!0
this.a42()},
bFE(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bm!==u||v.bQ!==f){v.Oq(new A.bj5(v,u,f),y.S)
v.bm=u
v.bQ=f
v.y2=!1}x=v.H!=null&&y.S.a(B.a6.prototype.gam.call(v)).d===0?0+Math.abs(y.S.a(B.a6.prototype.gam.call(v)).f):0
w=v.N$
if(w!=null)w.e7(y.S.a(B.a6.prototype.gam.call(v)).bwr(Math.max(v.gOS(),e-u)+x),!0)
v.y1=x},
pP(d){return this.aOs(d)},
Oe(d,e,f){var x=this.N$
if(x!=null)return this.adP(B.aRT(d),x,e,f)
return!1},
h3(d,e){this.ayA(y.x.a(d),e)},
av(d,e){var x,w,v=this
if(v.N$!=null&&v.dy.w){x=y.S
switch(B.q0(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=v.dy.c
w=v.N$
w.toString
w=new B.d(0,x-v.pP(w)-v.gML())
x=w
break
case 3:x=v.dy.c
w=v.N$
w.toString
w=new B.d(x-v.pP(w)-v.gML(),0)
x=w
break
case 1:x=v.N$
x.toString
x=new B.d(v.pP(x),0)
break
case 2:x=v.N$
x.toString
x=new B.d(0,v.pP(x))
break
default:x=null}e=e.a8(0,x)
x=v.N$
x.toString
d.fo(x,e)}},
hp(d){this.kL(d)
d.Mr(D.a77)}}
A.ZR.prototype={
dh(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a6.prototype.gam.call(q)),o=q.AW$.e
o.toString
x=y.A
w=x.a(o).c.gxE()
o=p.f
v=p.d
q.bFE(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.ab(w-v,0,u)
s=q.H!=null?Math.abs(o):0
v=Math.min(q.gML(),u)
r=q.AW$.e
r.toString
r=x.a(r).c.gOS()
x=t>0?-p.z+t:t
q.dy=E.mw(x,!0,null,t,w+s,r,v,o,w,null)},
pP(d){return 0},
i9(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cN(v)
w=B.hV(x,g==null?e.gnX():g)}else w=g
x=y.S
switch(B.q0(x.a(B.a6.prototype.gam.call(v)).a,x.a(B.a6.prototype.gam.call(v)).b).a){case 0:x=A.cjV(w,v.gML(),-1/0,1/0,-1/0)
break
case 3:x=A.cjV(w,1/0,-1/0,v.gML(),-1/0)
break
case 1:x=A.cjV(w,1/0,0,1/0,-1/0)
break
case 2:x=A.cjV(w,1/0,-1/0,1/0,0)
break
default:x=null}v.I6(d,v,f,x)},
yy(){return this.i9(D.cg,null,D.a3,null)},
tw(d){return this.i9(D.cg,null,D.a3,d)},
vF(d,e,f){return this.i9(d,null,e,f)},
tx(d,e){return this.i9(D.cg,d,D.a3,e)}}
A.aFL.prototype={
ba(d){var x
this.h9(d)
x=this.N$
if(x!=null)x.ba(d)},
b1(){this.fY()
var x=this.N$
if(x!=null)x.b1()}}
A.aFM.prototype={}
A.aq_.prototype={
ga3Q(){return null},
ga3D(){return null}}
A.a00.prototype={
v(d){return new A.aIx(this.c,!1,null)}}
A.a4e.prototype={
Z(){return new A.a4f()}}
A.a4f.prototype={
bJ(){var x,w=this
w.cY()
x=w.d
if(x!=null)x.dy.M(w.ga7n())
x=w.c
x.toString
x=B.mu(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.ac(w.ga7n())},
l(){var x=this.d
if(x!=null)x.dy.M(this.ga7n())
this.a4()},
b9M(){var x,w=this.c.AX(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.ak=v.k4
if(!x){v=w.eW
if(v!=null)v.aI()}}else if(w!=null)w.bO3(v.k4)},
v(d){return this.a.c}}
A.aIv.prototype={
gaD(){return y.j.a(B.cv.prototype.gaD.call(this))},
iu(d,e){this.vL(d,e)
y.j.a(B.cv.prototype.gaD.call(this)).AW$=this},
qs(){y.j.a(B.cv.prototype.gaD.call(this)).AW$=null
this.a43()},
fk(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.tD(d)
x=d.c
w=t.c
if(x!==w)t=B.O(x)!==B.O(w)||x.HT(w)
else t=!1
if(t){v=y.j.a(B.cv.prototype.gaD.call(u))
u.avf(x,v.bm,v.bQ)
v.au()}},
n0(){this.S6()
y.j.a(B.cv.prototype.gaD.call(this)).au()},
avf(d,e,f){var x=this,w=d.aza(x,e,f),v=x.p2
x.p2=x.hR(v,x.p1?new A.a4e(w,null):w,null)},
bqs(d,e){this.f.ES(this,new A.c9s(this,d,e))},
m6(d){this.p2=null
this.ne(d)},
nQ(d,e){y.j.a(B.cv.prototype.gaD.call(this)).scl(d)},
nW(d,e,f){},
oZ(d,e){y.j.a(B.cv.prototype.gaD.call(this)).scl(null)},
dP(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.QV.prototype={
eb(){return new A.aIv(this.d,this,D.bR)}}
A.a74.prototype={
gOS(){var x=this.AW$.e
x.toString
return y.A.a(x).c.gOS()},
gxE(){var x=this.AW$.e
x.toString
return y.A.a(x).c.gxE()},
aGy(d,e){this.AW$.bqs(d,e)}}
A.aIx.prototype={
bH(d){var x=this.c,w=x.ga3Q()
x.ga3D()
w=new A.aFN(null,w,null,B.bg(y.v))
w.bA()
w.scl(null)
return w},
bW(d,e){var x=this.c
e.H=x.ga3Q()
x.ga3D()}}
A.aFN.prototype={}
A.aMt.prototype={}
var z=a.updateTypes(["~()","~(aN<p,@>)","~(oA)","~({curve:iG,descendant:a6?,duration:aU,rect:E?})"])
A.clP.prototype={
$0(){return this.a},
$S:43}
A.clQ.prototype={
$0(){return this.a.a},
$S:63}
A.clR.prototype={
$0(){return this.a},
$S:43}
A.chM.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.bdK.prototype={
$1(d){return B.dU().$1("notification socket: "+B.m(d))},
$S:111}
A.bdL.prototype={
$1(d){var x,w=!1
if(d===D.cC){x=this.a
if(!x.as)if(!x.at){w=x.a.e
w=(w==null?"":w).length!==0}}if(w)this.a.iZ(!0)},
$S:362}
A.bdV.prototype={
$1(d){return d.a!==this.a.a},
$S:45}
A.bdW.prototype={
$1(d){return!d.f},
$S:45}
A.bdZ.prototype={
$1(d){return!d.f},
$S:45}
A.bdY.prototype={
$1(d){return!d.f},
$S:45}
A.bdX.prototype={
$1(d){return!d.f},
$S:45}
A.bdN.prototype={
$1(d){return d.a!==this.a.a},
$S:45}
A.bdO.prototype={
$1(d){return!d.f},
$S:45}
A.bdP.prototype={
$1(d){return!d.f},
$S:45}
A.bdS.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:45}
A.bdT.prototype={
$1(d){return!d.f},
$S:45}
A.bdU.prototype={
$1(d){return!d.f},
$S:45}
A.bdQ.prototype={
$1(d){return!d.f},
$S:45}
A.bdR.prototype={
$1(d){return!d.f},
$S:45}
A.bdM.prototype={
$1(d){return!d.f},
$S:45}
A.bj5.prototype={
$1(d){this.a.aGy(this.b,this.c)},
$S:z+2}
A.cqK.prototype={
$0(){var x=this.a,w=x.V,v=x.cJ
v===$&&B.e()
v=v.b.aa(v.a.gk())
if(w==null?v==null:w===v)return
w=x.cJ
x.V=w.b.aa(w.a.gk())
x.y2=!0
x.a42()},
$S:0}
A.c9s.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.avf(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.aaH.prototype
x.aS3=x.l})();(function installTearOffs(){var x=a._static_0,w=a._instance_1u,v=a._instance_0u,u=a.installInstanceTearOff
x(A,"cIM","cXN",0)
var t
w(t=A.Yb.prototype,"gbDP","bDQ",1)
v(t,"gec","l",0)
u(A.ZR.prototype,"gvE",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["i9","yy","tw","vF","tx"],3,0,0)
v(A.a4f.prototype,"ga7n","b9M",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.jq,[A.clP,A.clQ,A.clR,A.cqK,A.c9s])
u(A.chM,B.ko)
u(A.aCA,B.im)
u(A.Yb,A.aCA)
v(B.hh,[A.bdK,A.bdL,A.bdV,A.bdW,A.bdZ,A.bdY,A.bdX,A.bdN,A.bdO,A.bdP,A.bdS,A.bdT,A.bdU,A.bdQ,A.bdR,A.bdM,A.bj5])
v(B.a1,[A.wc,A.a_X,A.a4e])
v(B.a_,[A.aaH,A.aME,A.a4f])
u(A.aEl,A.aaH)
u(A.aBf,B.mW)
u(A.a7T,B.kb)
v(B.a7,[A.aq_,A.bf3,A.a74])
u(A.c9r,A.aq_)
u(A.aIn,A.aME)
u(A.aFL,E.el)
u(A.aFM,A.aFL)
u(A.aon,A.aFM)
u(A.ZR,A.aon)
u(A.a00,B.K)
u(A.aIv,B.cv)
u(A.QV,B.bh)
u(A.aIx,A.QV)
u(A.aMt,A.ZR)
u(A.aFN,A.aMt)
x(A.aCA,B.eR)
w(A.aaH,B.c7)
w(A.aME,B.fA)
w(A.aFL,B.bS)
x(A.aFM,E.ZQ)
x(A.aMt,A.a74)})()
B.jg(b.typeUniverse,JSON.parse('{"Yb":{"ar":[],"eR":[]},"wc":{"a1":[],"l":[]},"aEl":{"a_":["wc"]},"aBf":{"ar":[]},"a_X":{"a1":[],"l":[]},"aIn":{"a_":["a_X"]},"cZD":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"aon":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"ZR":{"el":[],"bS":["a8"],"a6":[],"bo":[]},"a4e":{"a1":[],"l":[]},"a00":{"K":[],"l":[]},"a4f":{"a_":["a4e"]},"aIv":{"cv":[],"cb":[],"A":[]},"QV":{"bh":[],"l":[]},"aIx":{"QV":[],"bh":[],"l":[]},"aFN":{"a74":[],"el":[],"bS":["a8"],"a6":[],"bo":[]}}'))
var y=(function rtii(){var x=B.N
return{I:x("kY"),v:x("hA"),e:x("w<kY>"),O:x("w<b>"),d:x("w<jC<@>>"),s:x("w<p>"),t:x("aY<p,@>"),P:x("aN<p,@>"),f:x("aN<@,@>"),w:x("hH"),x:x("a8"),y:x("cZD"),S:x("oA"),N:x("p"),_:x("as<kY>"),j:x("a74"),A:x("QV"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a7h=new G.cQ(54,54,27,null)
C.aSo=new B.aU(115e4)
C.N5=new B.D(14,10,14,0)
C.Nl=new B.D(16,6,16,0)
C.aVw=new B.D(16,8,16,6)
C.aWq=new B.D(9,4.5,9,4.5)
C.aWF=new B.D(5,0,5,0)
C.b_Z=new B.ad(61974,"MaterialIcons",!1)
C.oU=new B.ad(61495,"MaterialIcons",!1)
C.OU=new B.ad(63024,"MaterialIcons",!1)
C.b0z=new B.ad(63268,"MaterialIcons",!1)
C.ub=new B.ad(983079,"MaterialIcons",!1)
C.Pc=new B.ad(983082,"MaterialIcons",!1)
C.P_=new B.ad(63239,"MaterialIcons",!1)
C.bn4=x(["actor","fromUser","user","sender"],y.s)
C.Cn=x([],y.e)
C.bry=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.bBp={room:0,post:1}
C.bxX=new B.aX(C.bBp,["roomId","postId"],B.N("aX<p,p>"))
C.aTT=new B.D(11,11,11,11)
C.bFR=new A.bf3(1/0)
C.a7U=new B.bG(3.5,null,null,null)
C.q7=new B.bG(4.5,null,null,null)
C.ab1=new A.a7T(0,"small")
C.cl0=new A.a7T(1,"medium")
C.cl1=new A.a7T(2,"large")})();(function staticFields(){$.Yc=null})()};
(a=>{a["DUZVvt/MB4ajqxGS2sG2jQKahAY="]=a.current})($__dart_deferred_initializers__);