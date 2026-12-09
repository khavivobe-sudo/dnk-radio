((a,b)=>{a[b]=a[b]||{}})(self,"$__dart_deferred_initializers__")
$__dart_deferred_initializers__.current=function(a,b,c,$){var J,B,C,A={
cJy(d){var x,w,v,u,t,s,r,q,p,o,n,m,l,k="displayName",j={},i=A.aC3(d.h(0,"notification")),h=i.gd2(i)?i:d,g=B.ie(A.aC3(h.h(0,"data")),y.N,y.z)
for(x=0;x<7;++x){w=D.bfg[x]
v=A.il(h.h(0,w))
if(v!=null&&!g.aP(w))g.t(0,w,v)}for(u=D.blo.ghI(),u=u.gaG(u);u.B();){t=u.gY()
s=A.il(A.aC3(h.h(0,t.a)).h(0,"id"))
if(s!=null)g.cX(t.b,new A.c34(s))}r=j.a=A.cFd(h,D.bb0)
if(r.gam(r))j.a=A.aC3(g.h(0,"actor"))
u=j.a
if(u.gd2(u)){g.cX("actor",new A.c35(j))
q=A.il(j.a.h(0,"id"))
if(q==null)q=A.il(j.a.h(0,"userId"))
if(q!=null)g.cX("actorId",new A.c36(q))}u=A.il(h.h(0,"type"))
if(u==null)u=A.il(h.h(0,"event"))
if(u==null)u=A.il(h.h(0,"kind"))
if(u==null)u=A.il(h.h(0,"notificationType"))
if(u==null)u=A.il(g.h(0,"type"))
p=A.cJF(u==null?A.il(g.h(0,"event")):u)
u=A.il(j.a.h(0,k))
if(u==null)u=A.il(j.a.h(0,"name"))
o=u==null?A.il(j.a.h(0,"username")):u
if(o==null)o=A.il(g.h(0,k))
u=A.il(h.h(0,"title"))
n=u==null?A.il(h.h(0,"heading")):u
if(n==null)n=A.cI3(p,o)
u=A.il(h.h(0,"body"))
if(u==null)u=A.il(h.h(0,"message"))
if(u==null)u=A.il(h.h(0,"text"))
m=u==null?A.il(h.h(0,"content")):u
if(m==null)m=A.cI2(p,o)
u=A.c8X(h.h(0,"createdAt"))
if(u==null)u=A.c8X(h.h(0,"created_at"))
l=u==null?A.c8X(h.h(0,"timestamp")):u
if(l==null)l=new B.bd(Date.now(),0,!1)
u=A.il(h.h(0,"id"))
if(u==null)u=A.il(h.h(0,"notificationId"))
s=u==null?A.il(h.h(0,"eventId")):u
if(s==null)s="local-"+1000*Date.now()
u=h.h(0,"read")
t=J.la(u)
if(!(t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1"))){u=h.h(0,"isRead")
t=J.la(u)
u=t.n(u,!0)||t.n(u,1)||t.n(u,"true")||t.n(u,"1")}else u=!0
return new B.k6(s,p,n,m,g,u,l)},
cJF(d){var x,w="like",v="comment",u="room_live",t=C.e.P(d==null?"":d)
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
default:if(C.e.bP(x,"follow_"))return"follow"
if(C.e.bP(x,w))return w
if(C.e.bP(x,v))return v
if(C.e.bP(x,"room_")||C.e.A(x,"live"))return u
return x}},
cI3(d,e){var x=C.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
cI2(d,e){var x=C.e.P(e==null?"":e),w=x.length===0?"Ai \u0111\xf3":x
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
aC3(d){if(y.P.b(d))return d
if(y.f.b(d))return d.cP(0,new A.c_Q(),y.N,y.z)
return B.G(y.N,y.z)},
cFd(d,e){var x,w
for(x=0;x<4;++x){w=A.aC3(d.h(0,e[x]))
if(w.gd2(w))return w}return B.G(y.N,y.z)},
il(d){var x
if(typeof d=="string"){x=C.e.P(d)
return x.length===0?null:x}if(typeof d=="number")return B.m(d)
return null},
c8X(d){var x,w,v
if(d==null)return null
if(d instanceof B.bd)return d
if(typeof d=="number")return new B.bd(B.ho(C.c.an(d),0,!0),0,!0).j_()
x=B.m(d)
w=B.dJ(x,null)
if(w!=null&&x.length>=10)return new B.bd(B.ho(w,0,!0),0,!0).j_()
v=B.lX(x)
return v==null?null:v.j_()},
c34:function c34(d){this.a=d},
c35:function c35(d){this.a=d},
c36:function c36(d){this.a=d},
c_Q:function c_Q(){},
cft(d,e){var x,w=$.b_m,v=w==null
if(!v&&w.a===d&&w.c==d.e)return w
if(!v)w.alT()
v=B.a([],y.d)
x=new A.Sg(d,e,d.e,v,D.R_,$.an())
x.b3X()
return $.b_m=x},
Sg:function Sg(d,e,f,g,h,i){var _=this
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
ats:function ats(){}},D
J=c[1]
B=c[0]
C=c[2]
A=a.updateHolder(c[15],A)
D=c[67]
A.Sg.prototype={
b3X(){var x=this,w=x.d,v=x.b
w.push(v.bO("notification:new").qd(x.gbtF(),new A.b_k()))
w.push(v.gOD().aZ(new A.b_l(x)))
$.at.cq$.push(x)
x.ip(!0)},
pY(d){if(d===C.eW)this.ip(!0)},
btG(d){var x,w,v,u,t,s,r=this
if(r.as)return
try{x=A.cJy(d)
w=B.a([x],y.e)
t=r.e
J.i5(w,new B.az(t,new A.b_w(x),B.am(t).j("az<1>")))
w=r.e=w
if(w.length>200)w=r.e=J.cbJ(w,0,200)
r.f=new B.az(w,new A.b_x(),B.eA(w).j("az<1>")).gU(0)
r.x=!1
r.at=null
r.a_()}catch(s){v=B.N(s)
u=B.bo(s)
B.dP().$1("notification:new mapping failed: "+B.m(v)+"\n"+B.m(u))}},
ip(d){return this.bzz(d)},
ab8(){return this.ip(!1)},
bzz(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l
var $async$ip=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as){x=1
break}if(!d){s.x=s.e.length===0
s.at=null
s.a_()}u=4
x=7
return B.e(s.a.bwC(30),$async$ip)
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
J.i5(q,r.a)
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
Dz(d){return this.bw8(d)},
bw8(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n,m,l,k,j,i
var $async$Dz=B.h(function(e,f){if(e===1){t.push(f)
x=u}for(;;)switch(x){case 0:if(s.as||d.f){x=1
break}q=B.a([],y.e)
for(p=s.e,o=p.length,n=d.a,m=0;m<p.length;p.length===o||(0,B.U)(p),++m){l=p[m]
k=l.a
q.push(k===n?new B.k6(k,l.b,l.c,l.d,l.e,!0,l.r):l)}s.e=q
s.f=new B.az(q,new A.b_z(),y._).gU(0)
s.a_()
u=4
x=7
return B.e(s.a.bw5(B.a([n],y.s)),$async$Dz)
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
return B.k($async$Dz,w)},
XL(){var x=0,w=B.l(y.H),v,u=2,t=[],s=[],r=this,q,p,o,n,m,l,k,j
var $async$XL=B.h(function(d,e){if(d===1){t.push(e)
x=u}for(;;)switch(x){case 0:if(r.as||r.z){x=1
break}r.z=!0
q=r.e
p=B.a([],y.e)
for(o=r.e,n=o.length,m=0;m<o.length;o.length===n||(0,B.U)(o),++m){l=o[m]
p.push(new B.k6(l.a,l.b,l.c,l.d,l.e,!0,l.r))}r.e=p
r.f=0
r.a_()
u=4
x=7
return B.e(r.a.bw4(!0),$async$XL)
case 7:$.nH().a7e()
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
VU(d){return this.bqM(d)},
bqM(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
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
VW(d){return this.bqN(d)},
bqN(d){var x=0,w=B.l(y.H),v,u=2,t=[],s=this,r,q,p,o,n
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
p=B.a1(d,B.y(d).c)
x=7
return B.e(s.a.bqK(p),$async$VW)
case 7:if(s.f===0)$.nH().a7e()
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
return B.e(r.a.bqL(!0),$async$VV)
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
r.e=D.R_
r.f=0
r.r=null
r.w=!1
r.a_()
u=4
x=7
return B.e(r.a.bqJ(!0),$async$VS)
case 7:$.nH().a7e()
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
for(x=this.d,w=x.length,v=0;v<x.length;x.length===w||(0,B.U)(x),++v)x[v].X()
C.d.a3(x)
$.at.jT(this)},
l(){var x=this
if(x.as)return
x.as=!0
x.alT()
if($.b_m===x)$.b_m=null
x.ex()}}
A.ats.prototype={}
var z=a.updateTypes(["~(aJ<p,@>)","~()"])
A.c34.prototype={
$0(){return this.a},
$S:41}
A.c35.prototype={
$0(){return this.a.a},
$S:67}
A.c36.prototype={
$0(){return this.a},
$S:41}
A.c_Q.prototype={
$2(d,e){return new B.aY(B.m(d),e,y.t)},
$S:6}
A.b_k.prototype={
$1(d){return B.dP().$1("notification socket: "+B.m(d))},
$S:121}
A.b_l.prototype={
$1(d){if(d===C.cJ)this.a.ip(!0)},
$S:361}
A.b_w.prototype={
$1(d){return d.a!==this.a.a},
$S:43}
A.b_x.prototype={
$1(d){return!d.f},
$S:43}
A.b_A.prototype={
$1(d){return!d.f},
$S:43}
A.b_z.prototype={
$1(d){return!d.f},
$S:43}
A.b_y.prototype={
$1(d){return!d.f},
$S:43}
A.b_o.prototype={
$1(d){return d.a!==this.a.a},
$S:43}
A.b_p.prototype={
$1(d){return!d.f},
$S:43}
A.b_q.prototype={
$1(d){return!d.f},
$S:43}
A.b_t.prototype={
$1(d){return!this.a.A(0,d.a)},
$S:43}
A.b_u.prototype={
$1(d){return!d.f},
$S:43}
A.b_v.prototype={
$1(d){return!d.f},
$S:43}
A.b_r.prototype={
$1(d){return!d.f},
$S:43}
A.b_s.prototype={
$1(d){return!d.f},
$S:43}
A.b_n.prototype={
$1(d){return!d.f},
$S:43};(function installTearOffs(){var x=a._instance_1u,w=a._instance_0u
var v
x(v=A.Sg.prototype,"gbtF","btG",0)
w(v,"gdZ","l",1)})();(function inheritance(){var x=a.mixin,w=a.inheritMany,v=a.inherit
w(B.hl,[A.c34,A.c35,A.c36])
v(A.c_Q,B.i9)
v(A.ats,B.hS)
v(A.Sg,A.ats)
w(B.eO,[A.b_k,A.b_l,A.b_w,A.b_x,A.b_A,A.b_z,A.b_y,A.b_o,A.b_p,A.b_q,A.b_t,A.b_u,A.b_v,A.b_r,A.b_s,A.b_n])
x(A.ats,B.ex)})()
B.fG(b.typeUniverse,JSON.parse('{"Sg":{"aq":[],"ex":[]}}'))
var y=(function rtii(){var x=B.a8
return{I:x("k6"),e:x("x<k6>"),d:x("x<kv<@>>"),s:x("x<p>"),t:x("aY<p,@>"),P:x("aJ<p,@>"),f:x("aJ<@,@>"),N:x("p"),_:x("az<k6>"),z:x("@"),H:x("~")}})();(function constants(){var x=a.makeConstList
D.aLN=new B.C(9,4.5,9,4.5)
D.bb0=x(["actor","fromUser","user","sender"],y.s)
D.R_=x([],y.e)
D.bfg=x(["roomId","postId","commentId","userId","actorId","targetId","targetType"],y.s)
D.boO={room:0,post:1}
D.blo=new B.aR(D.boO,["roomId","postId"],B.a8("aR<p,p>"))})();(function staticFields(){$.b_m=null})()};
(a=>{a["3HpXl6uB7DQQ/3FAbDhZPC/c4Po="]=a.current})($__dart_deferred_initializers__);