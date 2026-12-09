((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,D,E,F,A={
cJw(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aC5(d.h(0,"notification")),h=i.gd2(i)?i:d,g=B.ib(A.aC5(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=C.bfh[x]
v=A.ij(h.h(0,w))
if(v!=null&&!g.aP(w))g.t(0,w,v)}for(u=C.blp.ghI(),u=u.gaG(u);u.B();){t=u.gY()
s=A.ij(A.aC5(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.cX(t.b,new A.c36(s))}r=j.a=A.cFd(h,C.bb1)
if(r.gam(r))j.a=A.aC5(g.h(0,"actor"))
u=j.a
if(u.gd2(u)){g.cX("actor",new A.c37(j))
q=A.ij(j.a.h(0,"id"))
if(q==null)q=A.ij(j.a.h(0,"userId"))
if(q!=null)g.cX("actorId",new A.c38(q))}u=A.ij(h.h(0,"type"))
if(u==null)u=A.ij(h.h(0,"event"))
if(u==null)u=A.ij(h.h(0,"kind"))
if(u==null)u=A.ij(h.h(0,"notificationType"))
if(u==null)u=A.ij(g.h(0,"type"))
p=A.cJD(u==null?A.ij(g.h(0,"event")):u)
u=A.ij(j.a.h(0,k))
if(u==null)u=A.ij(j.a.h(0,"name"))
o=u==null?A.ij(j.a.h(0,"username")):u
if(o==null)o=A.ij(g.h(0,k))
u=A.ij(h.h(0,"title"))
n=u==null?A.ij(h.h(0,"heading")):u
if(n==null)n=A.cI0(p,o)
u=A.ij(h.h(0,"body"))
if(u==null)u=A.ij(h.h(0,"message"))
if(u==null)u=A.ij(h.h(0,"text"))
m=u==null?A.ij(h.h(0,"content")):u
if(m==null)m=A.cI_(p,o)
u=A.c8Z(h.h(0,"createdAt"))
if(u==null)u=A.c8Z(h.h(0,"created_at"))
l=u==null?A.c8Z(h.h(0,"timestamp")):u
if(l==null)l=new B.bd(Date.now(),0,!1)
u=A.ij(h.h(0,"id"))
if(u==null)u=A.ij(h.h(0,"notificationId"))
s=u==null?A.ij(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.l9(u)
if(!(t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1"))){u=h.h(0,"isRead")
t=J.l9(u)
u=t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1")}else u=!0
return new B.k5(s,p,n,m,g,u,l)},
cJD(d){var x,w="like",v="comment",u="room_live",t=D.e.P(d==null?"":d)
t=B.k1(t.toLowerCase(),":","_")
t=B.k1(t,"-","_")
x=B.k1(t," ","_")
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
default:if(D.e.bP(x,"follow_"))return"follow"
if(D.e.bP(x,w))return w
if(D.e.bP(x,v))return v
if(D.e.bP(x,"room_")||D.e.A(x,"live"))return u
return x}},
cI0(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
cI_(d,e){var x=D.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aC5(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cP(0,new A.c_S(),y.N,y.z)
return B.G(y.N,y.z)},
cFd(d,e){var x,w
for(x=0;x<4;++x){w=A.aC5(d.h(0,e[x]))
if(w.gd2(w))return w}return B.G(y.N,y.z)},
ij(d){var x
if(typeof d=="string"){x=D.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
c8Z(d){var x,w,v
if(d==null)return null
if(d instanceof B.bd)return d
if(typeof d=="number")return new B.bd(B.hm(D.c.an(d),0,!0),0,!0).j_()
x=B.m(d)
w=B.dJ(x,null)
if(w!=null&&x.length>=10)return new B.bd(B.hm(w,0,!0),0,!0).j_()
v=B.lX(x)
return v==null?null:v.j_()},
c36:function c36(d){this.a=d},
c37:function c37(d){this.a=d},
c38:function c38(d){this.a=d},
c_S:function c_S(){},
cfu(d,e){var x,w=$.b_m,v=w==null
if(!v&&w.a===d&&w.c==d.e)return w
if(!v)w.alT()
v=B.a([],y.d)
x=new A.Sb(d,e,d.e,v,C.R0,$.an())
x.b3Z()
return $.b_m=x},
Sb:function Sb(d,e,f,g,h,i){var _=this
_.a=d
_.b=e
_.c=f
_.d=g
_.e=h
_.f=0
_.r=null
_.w=!1
_.x=!0
_.as=_.z=_.y=!1
_.at=null
_.cx$=0
_.cy$=i
_.dx$=_.db$=0},
b_k:function b_k(){},
b_l:function b_l(d){this.a=d},
b_w:function b_w(d){this.a=d},
b_x:function b_x(){},
b_A:function b_A(){},
b_z:function b_z(){},
b_y:function b_y(){},
b_o:function b_o(d){this.a=d},
b_p:function b_p(){},
b_q:function b_q(){},
b_t:function b_t(d){this.a=d},
b_u:function b_u(){},
b_v:function b_v(){},
b_r:function b_r(){},
b_s:function b_s(){},
b_n:function b_n(){},
atu:function atu(){},
uh:function uh(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
av_:function av_(d,e){var _=this
_.d=$
_.bC$=d
_.a0$=e
_.c=_.a=null},
asj:function asj(d,e,f,g){var _=this
_.b=d
_.c=e
_.d=f
_.a=g},
a4o:function a4o(){},
b8f(d,e,f,g,h,i,j,k,l,m,n,o,p,q){return new A.UL(j,o,d,i,f,g,m,n,e,p,h,!0,q,k,null)},
a1x:function a1x(d,e){this.a=d
this.b=e},
bSH:function bSH(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,a0,a1,a2,a3,a4,a5,a6,a7,a8,a9,b0,b1,b2,b3,b4,b5,b6,b7,b8,b9,c0){var _=this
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
UL:function UL(d,e,f,g,h,i,j,k,l,m,n,o,p,q,r){var _=this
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
axT:function axT(d,e){var _=this
_.f=_.e=_.d=null
_.D$=d
_.Z$=e
_.c=_.a=null},
aBE:function aBE(){},
c1K(d,e,f,g,h){return d==null?null:d.hv(new B.F(f,h,g,e))},
b0p:function b0p(d){this.a=d},
aha:function aha(){},
b3K:function b3K(d,e,f){this.a=d
this.b=e
this.c=f},
TI:function TI(){},
c7p:function c7p(d){this.a=d},
awj:function awj(){},
awk:function awk(){},
aiC:function aiC(){},
UP:function UP(d,e,f,g){var _=this
_.c=d
_.d=e
_.e=f
_.a=g},
YR:function YR(d,e){this.c=d
this.a=e},
YS:function YS(){this.c=this.a=this.d=null},
ay0:function ay0(d,e,f){var _=this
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
bSI:function bSI(d,e,f){this.a=d
this.b=e
this.c=f},
Lh:function Lh(){},
a0K:function a0K(){},
ay2:function ay2(d,e,f){this.c=d
this.d=e
this.a=f},
awl:function awl(d,e,f,g){var _=this
_.yM$=d
_.y1=$
_.y2=!0
_.bv=0
_.bI=!1
_.D=e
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
aBt:function aBt(){},
aiB(d,e){return new E.UO(new E.rl(d,e,!0,!0,!0,0,E.M8(),null),null)}},C,G
J=c[1]
B=c[0]
D=c[2]
E=c[10]
F=c[6]
A=a.updateHolder(c[13],A)
C=c[30]
G=c[38]
A.Sb.prototype={
b3Z(){var x=this,w=x.d,v=x.b
w.push(v.bO("notification:new").qd(x.gbtH(),new A.b_k()))
w.push(v.gOD().aZ(new A.b_l(x)))
$.as.cq$.push(x)
x.ip(!0)},
pY(d){if(d===D.eW)this.ip(!0)},
btI(d){var x,w,v,u,t,s,r=this
if(r.as)return
try{x=A.cJw(d)
w=B.a([x],y.e)
t=r.e
J.i3(w,new B.az(t,new A.b_w(x),B.am(t).j("az<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cbK(w,0,200)
r.f=new B.az(w,new A.b_x(),B.eA(w).j("az<1>")).gU(0)
r.x=!1
r.at=null
r.a_()}catch(s){v=B.N(s)
u=B.bo(s)
B.dP().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
ip(d){return this.bzB(d)},
ab8(){return this.ip(!1)},
bzB(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l
var $async$ip=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}if(!d){s.x=s.e.length===0
s.at=null
s.a_()}u=4
x=7
return B.e(s.a.bwE(30),$async$ip)
case 7:r=f
if(s.as){x=1
break}o=s.e=r.a
s.r=r.b
n=r.b
s.w=n!=null&&n.length!==0
s.f=new B.az(o,new A.b_A(),B.am(o).j("az<1>")).gU(0)
s.x=!1
s.at=null
s.a_()
u=2
x=6
break
case 4:u=3
l=t.pop()
o=B.N(l)
if(o instanceof B.aB){q=o
if(s.as){x=1
break}s.x=!1
s.at=q
s.a_()}else{p=o
if(s.as){x=1
break}s.x=!1
s.at=p
s.a_()}x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$ip,w)},
XH(){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$XH=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(s.as||s.y||!s.w||s.r==null){x=1
break}s.y=!0
s.a_()
u=4
x=7
return B.e(s.a.M1(s.r,30),$async$XH)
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
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$XH,w)},
DA(d){return this.bwa(d)},
bwa(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$DA=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.T)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.k5(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.az(q,new A.b_z(),y._).gU(0)
s.a_()
u=4
x=7
return B.e(s.a.bw7(B.a([n],y.s)),$async$DA)
case 7:u=2
x=6
break
case 4:u=3
i=t.pop()
r=B.N(i)
B.dP().$1("markNotificationsRead failed: "+B.m(r))
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$DA,w)},
XL(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$XL=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.T)(o),++m){l=o[m]
p.push(new B.k5(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.e(r.a.bw6(!0),$async$XL)
case 7:$.nK().a7e()
s.push(6)
x=5
break
case 4:u=3
j=t.pop()
if(!r.as){p=r.e=q
r.f=new B.az(p,new A.b_y(),B.eA(p).j("az<1>")).gU(0)}throw j
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$XL,w)},
VU(d){return this.bqO(d)},
bqO(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$VU=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}q=s.e
r=q
p=B.am(q).j("az<1>")
p=B.a1(new B.az(q,new A.b_o(d),p),p.j("X.E"))
s.e=p
s.f=new B.az(p,new A.b_p(),B.am(p).j("az<1>")).gU(0)
s.a_()
u=4
x=7
return B.e(s.a.eh("DELETE","/api/v1/notifications/"+d.a),$async$VU)
case 7:u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.az(p,new A.b_q(),B.eA(p).j("az<1>")).gU(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VU,w)},
VW(d){return this.bqP(d)},
bqP(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
var $async$VW=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.a===0){x=1
break}q=s.e
r=q
p=B.am(q).j("az<1>")
p=B.a1(new B.az(q,new A.b_t(d),p),p.j("X.E"))
s.e=p
s.f=new B.az(p,new A.b_u(),B.am(p).j("az<1>")).gU(0)
s.a_()
u=4
p=B.a1(d,B.x(d).c)
x=7
return B.e(s.a.bqM(p),$async$VW)
case 7:if(s.f===0)$.nK().a7e()
u=2
x=6
break
case 4:u=3
n=t.pop()
if(!s.as){p=s.e=r
s.f=new B.az(p,new A.b_v(),B.eA(p).j("az<1>")).gU(0)
s.a_()}throw n
x=6
break
case 3:x=2
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VW,w)},
VV(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m
var $async$VV=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
p=r.e
q=p
o=B.am(p).j("az<1>")
o=B.a1(new B.az(p,new A.b_r(),o),o.j("X.E"))
r.e=o
r.f=o.length
r.a_()
u=4
x=7
return B.e(r.a.bqN(!0),$async$VV)
case 7:s.push(6)
x=5
break
case 4:u=3
m=t.pop()
if(!r.as){o=r.e=q
r.f=new B.az(o,new A.b_s(),B.eA(o).j("az<1>")).gU(0)}throw m
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VV,w)},
VS(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n
var $async$VS=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
r.e=C.R0
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.e(r.a.bqL(!0),$async$VS)
case 7:$.nK().a7e()
s.push(6)
x=5
break
case 4:u=3
n=t.pop()
if(!r.as){o=r.e=q
r.f=new B.az(o,new A.b_n(),B.eA(o).j("az<1>")).gU(0)}throw n
s.push(6)
x=5
break
case 3:s=[2]
case 5:u=2
r.z=!1
if(!r.as)r.a_()
x=s.pop()
break
case 6:case 1:return B.j(v,w)
case 2:return B.i(t.at(-1),w)}})
return B.k($async$VS,w)},
alT(){var x,w,v
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.T)(x),++v)x[v].X()
D.d.a3(x)
$.as.jT(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.alT()
if($.b_m===x)$.b_m=null
x.ex()}}
A.atu.prototype={}
A.uh.prototype={
W(){return new A.av_(null,null)}}
A.av_.prototype={
gef(){var x,w=this,v=w.d
if(v===$){x=B.bl(null,C.aHP,null,1,null,w)
w.d!==$&&B.ap()
w.d=x
v=x}return v},
a5(){this.ad()
this.a.toString
this.gef().jU(!0)},
bB(){this.cG()
this.rv()},
aJ(d){this.aW(d)
this.a.toString},
rv(){var x,w,v=this,u=v.c
u.toString
x=B.j3(u)
v.a.toString
if(x){u=v.gef()
w=u.r
if(w!=null&&w.a!=null)u.aV()}else{u=v.gef()
w=u.r
if(!(w!=null&&w.a!=null))u.jU(!0)}},
l(){this.gef().l()
this.aKj()},
u(d){var x=null,w=this.a.c,v=w*2.4,u=B.j3(d),t=u?x:this.gef()
return new B.c1(B.ax(B.bX(x,x,!1,x,new A.asj(t,w,this.a.d,t),D.a3,!1),v,v),x)}}
A.asj.prototype={
au(d,e){var x,w,v,u,t=null,s=this.b
if(s==null)x=t
else{s=s.x
s===$&&B.d()
x=s}if(x==null)x=1
w=new B.c(e.a*0.5,e.b*0.5)
v=e.ger()*0.5
$.I()
s=B.t()
u=this.d
s.sN(new B.cO(D.z,0.5,D.l,t,0,B.a([u.i(0.24+0.3*x),u.i(0)],y.O),t,t).aE(B.cy(w,v)))
d.ab(w,v,s)
s=B.t()
s.r=u.gk()
d.ab(w,this.c*0.5*(0.92+0.08*x),s)},
bM(d){return d.c!==this.c||!d.d.n(0,this.d)||d.b!=this.b}}
A.a4o.prototype={
l(){var x=this,w=x.a0$
if(w!=null)w.K(x.gbR())
x.a0$=null
x.a4()},
b_(){this.bc()
this.bb()
this.bS()}}
A.a1x.prototype={
V(){return"_SliverAppVariant."+this.b}}
A.bSH.prototype={
gLU(){return this.dx},
gvJ(){var x=this,w=x.db
if(w==null)w=x.go+x.k4
return Math.max(x.dy+w,x.dx)},
ato(d,e,f){var x,w,v,u,t,s,r,q,p,o=this,n=null
o.gvJ()
x=o.dx
w=o.go
Math.max(x-o.k4-o.dy-w,0)
v=!0
if(!f){u=e>o.gvJ()-x
v=u}t=o.p3
A:{if(C.a6Q===t){u=o.c
break A}if(C.c4N===t||C.c4O===t){u=v?1:0
u=B.EF(o.c,G.ya,D.eI,u)
break A}u=n}s=o.gvJ()
r=Math.max(x,o.gvJ()-e)
if(o.c==null)q=o.f!=null
else q=!1
p=o.f
q=q?B.bz(n,n,n,p,!1,n,n,n,!1,n,!1,n,n,!0,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,n,D.a5,n):p
p=v?o.w:0
return B.cdS(E.fh(o.d,o.ay,o.R8,!0,!0,o.as,o.r,1,o.CW,o.p2,p,!1,q,!1,o.at,o.ax,o.a,o.id,!0,o.x,o.y,o.fy,o.z,o.k3,u,o.cy,o.k2,w,1,o.k1,!0),r,!0,v,s,x,1)},
F8(d){var x,w,v=this,u=!0
if(J.n(v.a,d.a))if(J.n(v.c,d.c)){x=v.d
w=d.d
if(x==null?w==null:x===w)if(J.n(v.f,d.f))if(J.n(v.r,d.r))if(v.k4===d.k4)if(v.w==d.w)if(v.as.n(0,d.as))if(v.cy==d.cy)if(v.db==d.db)if(v.dy===d.dy)if(v.RG===d.RG)if(v.rx==d.rx)if(v.ry==d.ry)if(v.to==d.to)if(v.go===d.go)if(v.id==d.id)u=v.p4!==d.p4}return u},
p(d){return"<optimized out>#"+B.cw(this)+"(topPadding: "+D.c.aL(this.dy,1)+", bottomHeight: "+D.c.aL(this.k4,1)+", ...)"},
ga_U(){return this.ry},
ga_I(){return this.to}}
A.UL.prototype={
W(){return new A.axT(null,null)}}
A.axT.prototype={
bku(){this.a.toString
var x=this.d=null
this.f=D.oo.tI(!1,!1)?C.btk:x},
bkw(){this.a.toString
this.e=null},
a5(){this.ad()
this.bku()
this.bkw()},
aJ(d){this.aW(d)
this.a.toString},
u(a2){var x,w,v,u,t,s,r,q,p,o,n,m,l,k,j,i,h,g,f,e=this,d=null,a0=e.a.x,a1=a0==null?d:a0.d.b
if(a1==null)a1=0
a0=y.w
x=B.aA(a2,D.c0,a0).w.r.b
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
a0=B.aA(a2,d,a0).w
e.a.toString
f=p==null?d:p.d.b
if(f==null)f=0
return B.aeU(new A.UP(new A.bSH(v,!0,r,q,!0,s,p,o,n,d,m,!1,l,d,d,d,!0,d,!1,k,t,u,x,!1,!0,d,g,w,d,d,d,f,!1,!0,d,C.a6Q,a0.z,d,e,j,i,h),!0,!1,d),a2,!0,!1,!1,!1)}}
A.aBE.prototype={
b_(){this.bc()
this.bb()
this.h1()},
l(){var x=this,w=x.Z$
if(w!=null)w.K(x.gfR())
x.Z$=null
x.a4()}}
A.b0p.prototype={}
A.aha.prototype={
gJO(){var x,w=this
if(w.J$==null)return 0
switch(B.cu(y.S.a(B.a2.prototype.gak.call(w)).a).a){case 1:x=w.J$.gH().b
break
case 0:x=w.J$.gH().a
break
default:x=null}return x},
aAe(d,e){},
ap(){this.y2=!0
this.a08()},
bvs(d,e,f){var x,w,v=this,u=Math.min(d,e)
if(v.y2||v.bv!==u||v.bI!==f){v.Lt(new A.b3K(v,u,f),y.S)
v.bv=u
v.bI=f
v.y2=!1}x=v.D!=null&&y.S.a(B.a2.prototype.gak.call(v)).d===0?0+Math.abs(y.S.a(B.a2.prototype.gak.call(v)).f):0
w=v.J$
if(w!=null)w.dK(y.S.a(B.a2.prototype.gak.call(v)).bmQ(Math.max(v.gLU(),e-u)+x),!0)
v.y1=x},
oz(d){return this.aGM(d)},
Lh(d,e,f){var x=this.J$
if(x!=null)return this.a9k(B.aGl(d),x,e,f)
return!1},
fz(d,e){this.asQ(y.x.a(d),e)},
au(d,e){var x,w,v=this
if(v.J$!=null&&v.dy.w){x=y.S
switch(B.oI(x.a(B.a2.prototype.gak.call(v)).a,x.a(B.a2.prototype.gak.call(v)).b).a){case 0:x=v.dy.c
w=v.J$
w.toString
w=new B.c(0,x-v.oz(w)-v.gJO())
x=w
break
case 3:x=v.dy.c
w=v.J$
w.toString
w=new B.c(x-v.oz(w)-v.gJO(),0)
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
default:x=null}e=e.a8(0,x)
x=v.J$
x.toString
d.eX(x,e)}},
fS(d){this.k0(d)
d.Jv(D.a35)}}
A.TI.prototype={
d0(){var x,w,v,u,t,s,r,q=this,p=y.S.a(B.a2.prototype.gak.call(q)),o=q.yM$.e
o.toString
x=y.A
w=x.a(o).c.gvJ()
o=p.f
v=p.d
q.bvs(v,w,o>0)
u=Math.max(0,p.r-o)
t=B.a4(w-v,0,u)
s=q.D!=null?Math.abs(o):0
v=Math.min(q.gJO(),u)
r=q.yM$.e
r.toString
r=x.a(r).c.gLU()
x=t>0?-p.z+t:t
q.dy=E.lw(x,!0,null,t,w+s,r,v,o,w,null)},
oz(d){return 0},
hy(d,e,f,g){var x,w,v=this
if(e!=null){x=e.cA(v)
w=B.hp(x,g==null?e.gmV():g)}else w=g
x=y.S
switch(B.oI(x.a(B.a2.prototype.gak.call(v)).a,x.a(B.a2.prototype.gak.call(v)).b).a){case 0:x=A.c1K(w,v.gJO(),-1/0,1/0,-1/0)
break
case 3:x=A.c1K(w,1/0,-1/0,v.gJO(),-1/0)
break
case 1:x=A.c1K(w,1/0,0,1/0,-1/0)
break
case 2:x=A.c1K(w,1/0,-1/0,1/0,0)
break
default:x=null}v.Fp(d,v,f,x)},
wy(){return this.hy(D.ca,null,D.a2,null)},
qR(d){return this.hy(D.ca,null,D.a2,d)},
tZ(d,e,f){return this.hy(d,null,e,f)},
qS(d,e){return this.hy(D.ca,d,D.a2,e)}}
A.awj.prototype={
b5(d){var x
this.fC(d)
x=this.J$
if(x!=null)x.b5(d)},
aT(){this.fs()
var x=this.J$
if(x!=null)x.aT()}}
A.awk.prototype={}
A.aiC.prototype={
ga_U(){return null},
ga_I(){return null}}
A.UP.prototype={
u(d){return new A.ay2(this.c,!1,null)}}
A.YR.prototype={
W(){return new A.YS()}}
A.YS.prototype={
bB(){var x,w=this
w.cG()
x=w.d
if(x!=null)x.dy.K(w.ga3k())
x=w.c
x.toString
x=B.lu(x,null)
if(x==null)x=null
else{x=x.d
x.toString}w.d=x
if(x!=null)x.dy.a6(w.ga3k())},
l(){var x=this.d
if(x!=null)x.dy.K(this.ga3k())
this.a4()},
b17(){var x,w=this.c.yO(y.y),v=this.d
if(v.dy.a){x=w==null
if(!x)w.aj=v.k4
if(!x){v=w.em
if(v!=null)v.aV()}}else if(w!=null)w.bCS(v.k4)},
u(d){return this.a.c}}
A.ay0.prototype={
gaC(){return y.j.a(B.cf.prototype.gaC.call(this))},
hP(d,e){this.u4(d,e)
y.j.a(B.cf.prototype.gaC.call(this)).yM$=this},
p9(){y.j.a(B.cf.prototype.gaC.call(this)).yM$=null
this.a09()},
eS(d){var x,w,v,u=this,t=u.e
t.toString
y.A.a(t)
u.qZ(d)
x=d.c
w=t.c
if(x!==w)t=B.a6(x)!==B.a6(w)||x.F8(w)
else t=!1
if(t){v=y.j.a(B.cf.prototype.gaC.call(u))
u.apG(x,v.bv,v.bI)
v.ap()}},
m6(){this.OW()
y.j.a(B.cf.prototype.gaC.call(this)).ap()},
apG(d,e,f){var x=this,w=d.ato(x,e,f),v=x.p2
x.p2=x.hk(v,x.p1?new A.YR(w,null):w,null)},
bh2(d,e){this.f.Ct(this,new A.bSI(this,d,e))},
le(d){this.p2=null
this.mh(d)},
mO(d,e){y.j.a(B.cf.prototype.gaC.call(this)).sc9(d)},
mU(d,e,f){},
nQ(d,e){y.j.a(B.cf.prototype.gaC.call(this)).sc9(null)},
dv(d){var x=this.p2
if(x!=null)d.$1(x)}}
A.Lh.prototype={
dP(){return new A.ay0(this.d,this,D.bO)}}
A.a0K.prototype={
gLU(){var x=this.yM$.e
x.toString
return y.A.a(x).c.gLU()},
gvJ(){var x=this.yM$.e
x.toString
return y.A.a(x).c.gvJ()},
aAe(d,e){this.yM$.bh2(d,e)}}
A.ay2.prototype={
bz(d){var x=this.c,w=x.ga_U()
x.ga_I()
w=new A.awl(null,w,null,B.b6(y.v))
w.br()
w.sc9(null)
return w},
bJ(d,e){var x=this.c
e.D=x.ga_U()
x.ga_I()}}
A.awl.prototype={}
A.aBt.prototype={}
var z=a.updateTypes(["~()","~(aJ<q,@>)","~(no)","~({curve:i8,descendant:a2?,duration:aN,rect:F?})"])
A.c36.prototype={
$0(){return this.a},
$S:41}
A.c37.prototype={
$0(){return this.a.a},
$S:63}
A.c38.prototype={
$0(){return this.a},
$S:41}
A.c_S.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.b_k.prototype={
$1(d){return B.dP().$1("notification socket: "+B.m(d))},
$S:99}
A.b_l.prototype={
$1(d){if(d===D.cJ)this.a.ip(!0)},
$S:350}
A.b_w.prototype={
$1(d){return d.a!==this.a.a},
$S:42}
A.b_x.prototype={
$1(d){return!d.f},
$S:42}
A.b_A.prototype={
$1(d){return!d.f},
$S:42}
A.b_z.prototype={
$1(d){return!d.f},
$S:42}
A.b_y.prototype={
$1(d){return!d.f},
$S:42}
A.b_o.prototype={
$1(d){return d.a!==this.a.a},
$S:42}
A.b_p.prototype={
$1(d){return!d.f},
$S:42}
A.b_q.prototype={
$1(d){return!d.f},
$S:42}
A.b_t.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:42}
A.b_u.prototype={
$1(d){return!d.f},
$S:42}
A.b_v.prototype={
$1(d){return!d.f},
$S:42}
A.b_r.prototype={
$1(d){return!d.f},
$S:42}
A.b_s.prototype={
$1(d){return!d.f},
$S:42}
A.b_n.prototype={
$1(d){return!d.f},
$S:42}
A.b3K.prototype={
$1(d){this.a.aAe(this.b,this.c)},
$S:z+2}
A.c7p.prototype={
$0(){var x=this.a,w=x.R,v=x.eB
v===$&&B.d()
v=v.b.aa(v.a.gk())
if(w==null?v==null:w===v)return
w=x.eB
x.R=w.b.aa(w.a.gk())
x.y2=!0
x.a08()},
$S:0}
A.bSI.prototype={
$0(){var x=this.a,w=x.e
w.toString
x.apG(y.A.a(w).c,this.b,this.c)},
$S:0};(function aliases(){var x=A.a4o.prototype
x.aKj=x.l})();(function installTearOffs(){var x=a._instance_1u,w=a._instance_0u,v=a.installInstanceTearOff
var u
x(u=A.Sb.prototype,"gbtH","btI",1)
w(u,"gdZ","l",0)
v(A.TI.prototype,"gtY",0,0,null,["$4$curve$descendant$duration$rect","$0","$1$rect","$3$curve$duration$rect","$2$descendant$rect"],["hy","wy","qR","tZ","qS"],3,0,0)
w(A.YS.prototype,"ga3k","b17",0)})();(function inheritance(){var x=a.mixin,w=a.mixinHard,v=a.inheritMany,u=a.inherit
v(B.iP,[A.c36,A.c37,A.c38,A.c7p,A.bSI])
u(A.c_S,B.j7)
u(A.atu,B.hQ)
u(A.Sb,A.atu)
v(B.fR,[A.b_k,A.b_l,A.b_w,A.b_x,A.b_A,A.b_z,A.b_y,A.b_o,A.b_p,A.b_q,A.b_t,A.b_u,A.b_v,A.b_r,A.b_s,A.b_n,A.b3K])
v(B.V,[A.uh,A.UL,A.YR])
v(B.U,[A.a4o,A.aBE,A.YS])
u(A.av_,A.a4o)
u(A.asj,B.lV)
u(A.a1x,B.jq)
v(B.a7,[A.aiC,A.b0p,A.a0K])
u(A.bSH,A.aiC)
u(A.axT,A.aBE)
u(A.awj,E.e4)
u(A.awk,A.awj)
u(A.aha,A.awk)
u(A.TI,A.aha)
u(A.UP,B.H)
u(A.ay0,B.cf)
u(A.Lh,B.ba)
u(A.ay2,A.Lh)
u(A.aBt,A.TI)
u(A.awl,A.aBt)
x(A.atu,B.ex)
w(A.a4o,B.bQ)
w(A.aBE,B.fs)
w(A.awj,B.bH)
x(A.awk,E.TH)
x(A.aBt,A.a0K)})()
B.iI(b.typeUniverse,JSON.parse('{"Sb":{"aq":[],"ex":[]},"uh":{"V":[],"f":[]},"av_":{"U":["uh"]},"asj":{"aq":[]},"UL":{"V":[],"f":[]},"axT":{"U":["UL"]},"cz5":{"e4":[],"bH":["a3"],"a2":[],"bf":[]},"aha":{"e4":[],"bH":["a3"],"a2":[],"bf":[]},"TI":{"e4":[],"bH":["a3"],"a2":[],"bf":[]},"YR":{"V":[],"f":[]},"UP":{"H":[],"f":[]},"YS":{"U":["YR"]},"ay0":{"cf":[],"bV":[],"w":[]},"Lh":{"ba":[],"f":[]},"ay2":{"Lh":[],"ba":[],"f":[]},"awl":{"a0K":[],"e4":[],"bH":["a3"],"a2":[],"bf":[]}}'))
var y=(function rtii(){var x=B.ad
return{I:x("k5"),v:x("h_"),e:x("z<k5>"),O:x("z<b>"),d:x("z<ku<@>>"),s:x("z<q>"),t:x("aY<q,@>"),P:x("aJ<q,@>"),f:x("aJ<@,@>"),w:x("hc"),x:x("a3"),y:x("cz5"),S:x("no"),N:x("q"),_:x("az<k5>"),j:x("a0K"),A:x("Lh"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
C.a3g=new F.cD(54,54,27,null)
C.aHP=new B.aN(115e4)
C.JA=new B.C(14,10,14,0)
C.JQ=new B.C(16,6,16,0)
C.JW=new B.C(16,8,16,6)
C.aLO=new B.C(9,4.5,9,4.5)
C.aM1=new B.C(5,0,5,0)
C.aPX=new B.a9(61974,"MaterialIcons",!1)
C.oa=new B.a9(61495,"MaterialIcons",!1)
C.Lm=new B.a9(63024,"MaterialIcons",!1)
C.aQw=new B.a9(63268,"MaterialIcons",!1)
C.t4=new B.a9(983079,"MaterialIcons",!1)
C.LE=new B.a9(983082,"MaterialIcons",!1)
C.Ls=new B.a9(63239,"MaterialIcons",!1)
C.bb1=x(["actor","fromUser","user","sender"],y.s)
C.R0=x([],y.e)
C.bfh=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
C.boP={room:0,post:1}
C.blp=new B.aR(C.boP,["roomId","postId"],B.ad("aR<q,q>"))
C.aJk=new B.C(11,11,11,11)
C.btk=new A.b0p(1/0)
C.a3Q=new B.bt(3.5,null,null,null)
C.pj=new B.bt(4.5,null,null,null)
C.a6Q=new A.a1x(0,"small")
C.c4N=new A.a1x(1,"medium")
C.c4O=new A.a1x(2,"large")})();(function staticFields(){$.b_m=null})()};
(a=>{a["KBAjXUVH9Q4zuusLJ/HBDwtFYlI="]=a.current})($__dart_deferred_initializers__);