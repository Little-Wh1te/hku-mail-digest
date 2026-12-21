#!/usr/bin/env python3
"""Generate a small FICTIONAL demo dataset (inbox + bodies + LLM cache) for screenshots.

All subjects, senders, addresses and dates below are invented for UI previews.
They do NOT come from any real mailbox. Run from this directory:

    python3 make_demo_data.py

then launch the app in demo mode:

    cd app
    Demo_DEMO_DATA="$PWD/Test/DemoData" Demo_DEMO_NOW="2026-12-11T18:30:00+08:00" \
      Demo_DEMO_TAB=home "build/Demo 邮件摘要.app/Contents/MacOS/DemoMailDigest"
"""
import hashlib
import json
import os
from datetime import datetime, timezone, timedelta

HERE = os.path.dirname(os.path.abspath(__file__))
HKT = timezone(timedelta(hours=8))
DEMO_NOW = datetime(2026, 12, 11, 18, 30, tzinfo=HKT)
ME = "demo.student@example.edu"


def rfc(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%S+08:00")


# (id, received, sender_name, sender_addr, subject, body, category, importance, kind,
#  summary, action, action_required, deadlines, course_code, org, role, channel)
M = [
    ("demo-01", "2026-12-11 16:40", "Teacher Zhang (via DemoLMS)", "no-reply@moodle.example.edu",
     "DEMO101_2B_2026 — Final report & presentation",
     "Dear students,\n\nA reminder that the final group report and the presentation slides for DEMO101 must be uploaded to DemoLMS by 8 January 2027, 23:59. One submission per group is enough — please make sure the file names include your group number.\n\nLate submissions will not be accepted.\n\nBest,\nTeacher Zhang\nCourse Instructor",
     "course", 4, "作业截止",
     "DEMO101 期末报告与展示 PPT 须于 2027 年 1 月 8 日 23:59 前在 DemoLMS 提交，每组各一份。",
     "1月8日 23:59 前在 DemoLMS 提交期末报告与 PPT", True,
     [("2027-01-08 23:59", "uploaded to DemoLMS by 8 January 2027, 23:59")],
     "DEMO101", "Demo School", "", "DemoLMS"),
    ("demo-02", "2026-12-11 15:21", "Demo Programme Office", "programme.office@example.edu",
     "Campus Shuttle Bus for Masters Students (14–20 Dec 2026)",
     "The free shuttle service for Masters students will run from 14 to 20 December 2026 between Kowloon Tong and the Cyberport campus. Please present your student card when boarding. The full timetable is attached.\n\nDemo Programme Office",
     "admin", 2, "校园交通",
     "学院公布 12 月 14–20 日硕士生免费穿梭巴士（九龙塘 / 数码港）时刻表，乘车需出示学生证。",
     "", False, [],
     "", "Demo Programme Office", "", ""),
    ("demo-03", "2026-12-11 14:10", "Demo General Office", "general.office@example.edu",
     "IMPORTANT: Election of Postgraduate Student Representative – Election Meeting",
     "An election meeting for the Postgraduate Student Representative will be held online at 15:30 on 18 December 2026. Students who wish to attend should register and submit questions by 12:00 noon on 18 December 2026. The DemoMeet link will be sent after registration.\n\nDemo General Office",
     "admin", 3, "选举通知",
     "12 月 18 日 15:30 线上举行研究生代表选举会议，报名及提问截止当日 12:00。",
     "12月18日 12:00 前在线报名并提交提问", True,
     [("2026-12-18 12:00", "register and submit questions by 12:00 noon, 18 December 2026")],
     "", "Demo General Office", "", "DemoMeet"),
    ("demo-04", "2026-12-11 13:39", "Demo Events", "events-digest@example.edu",
     "Campus Weekly Events Digest (11 Dec 2026)",
     "Here is this week's round-up of campus activities: the Winter Concert, an archery taster class and the weekend makers' market. Scroll down for registration links and opening hours.",
     "noise", 2, "活动汇总",
     "本周校园活动汇总：冬日音乐会、射箭体验班与周末市集，可直接查看报名链接。",
     "", False, [],
     "", "", "", ""),
    ("demo-05", "2026-12-11 13:22", "Demo Career Centre", "career@example.edu",
     "Register Now | Company Visit – Example Logistics (8 Jan 2027)",
     "We are organising a company visit to the Example Logistics headquarters in Hong Kong on 8 January 2027, 14:00–17:00. Registration closes at 12:00 noon on 18 December 2026 and seats are limited. Please register on the Demo Portal.\n\nDemo Career Centre",
     "career", 4, "企业参访",
     "示例学院组织 1 月 8 日 14:00–17:00 参观 Example Logistics 香港总部，报名截止 12 月 18 日 12:00，名额有限。",
     "12月18日 12:00 前在 Demo Portal 报名", True,
     [("2026-12-18 12:00", "registration closes at 12:00 noon on 18 December 2026")],
     "", "Demo Career Centre", "", "Demo Portal"),
    ("demo-06", "2026-12-11 13:05", "Lihua (via DemoLMS)", "no-reply@moodle.example.edu",
     "[DEMO102_2B_2026] Case 2 and 3",
     "Hi all,\n\nCase 2 and Case 3 are now on DemoLMS. Each team is expected to give a short sharing in class on Wednesday, 16 December, and there will be an open discussion on Saturday, 19 December. Please read both cases before the sessions.\n\nLihua",
     "course", 4, "案例讨论",
     "DEMO102 的 Case 2 和 3 已上传 DemoLMS：12 月 16 日周三课堂小组分享，12 月 19 日周六开放讨论。",
     "准备 Case 2 小组分享，12 月 16 日课堂展示", True,
     [("2026-12-16", "a short sharing in class on Wednesday, 16 December"),
      ("2026-12-19", "an open discussion on Saturday, 19 December")],
     "DEMO102", "Demo School", "", "DemoLMS"),
    ("demo-07", "2026-12-11 11:05", "Demo Programme Office", "programme.office@example.edu",
     "New Marketing Internship Opportunity – Acme Demo Retail (Jan–Jun 2027)",
     "Acme Demo Retail is offering a six-month marketing internship from January to June 2027. Interested students should send a CV to careers@example.edu by 11 December 2026, 23:59. Please put “Acme Demo Internship” in the subject line.\n\nDemo Programme Office",
     "career", 4, "岗位内推",
     "Acme Demo Retail 招聘 2027 年 1–6 月市场实习生，12 月 11 日 23:59 前把简历发至 careers@example.edu。",
     "今天 23:59 前把简历发至 careers@example.edu", True,
     [("2026-12-11 23:59", "send a CV to careers@example.edu by 11 December 2026, 23:59")],
     "", "Acme Demo Retail", "Marketing Intern", "邮件投递"),
    ("demo-08", "2026-12-11 09:30", "DemoLMS", "no-reply@moodle.example.edu",
     "Assignment submission confirmation – Lecture 3 Classwork",
     "This is a confirmation that you have submitted DEMO102 Lecture 3 Classwork (3 takeaways) on 11 December 2026, 09:29. No further action is needed.",
     "noise", 1, "提交回执",
     "DemoLMS 确认你已提交 DEMO102 Lecture 3 课堂作业（3 takeaways）。",
     "", False, [],
     "DEMO102", "", "", ""),
    ("demo-09", "2026-12-10 16:20", "Demo Programme Office", "programme.office@example.edu",
     "Register Now: Project-Based Capstone Briefing Session 2026-27",
     "The Project-Based Capstone briefing will be held online at 15:00 on 12 December 2026. Please register by 15:00 on 12 December 2026. The briefing covers project allocation, supervisor matching and assessment.\n\nDemo Programme Office",
     "course", 4, "说明会",
     "12 月 12 日 15:00 线上举行 Capstone 说明会，需提前报名，会后分配项目导师。",
     "12月12日 15:00 前报名 Capstone 说明会", True,
     [("2026-12-12 15:00", "register by 15:00 on 12 December 2026")],
     "", "Demo Programme Office", "", "DemoMeet"),
    ("demo-10", "2026-12-10 10:15", "Demo Finance Office", "finance@example.edu",
     "Your Semester 2 invoice is ready",
     "Your invoice for Semester 2 is now available on the Demo Portal. The amount due is HK$42,000 and must be paid by 22 December 2026. A late payment fee may apply after the deadline.\n\nDemo Finance Office",
     "admin", 4, "缴费账单",
     "财务处已发出第二学期账单（HK$42,000），须于 12 月 22 日前在 Portal 缴清。",
     "12月22日前在 Portal 缴清第二学期账单", True,
     [("2026-12-22", "must be paid by 22 December 2026")],
     "", "Demo Finance Office", "", "Demo Portal"),
    ("demo-11", "2026-12-10 09:05", "Teacher Zhang (via DemoLMS)", "no-reply@moodle.example.edu",
     "DEMO101_2B_2026: Team list & group assignment",
     "Dear all,\n\nThe team list is now published on DemoLMS. Case 2 is due on 21 December 2026, Case 3 on 7 January 2027, and Case 4 on 14 January 2027. Each team should submit one document per case.\n\nTeacher Zhang",
     "course", 5, "分组截止",
     "DEMO101 小组名单已公布，Case 2 至 Case 4 分别于 12 月 21 日、1 月 7 日、1 月 14 日截止。",
     "记入日历：12月21日交 Case 2、1月7日交 Case 3、1月14日交 Case 4", True,
     [("2026-12-21", "Case 2 is due on 21 December 2026"),
      ("2027-01-07", "Case 3 on 7 January 2027"),
      ("2027-01-14", "Case 4 on 14 January 2027")],
     "DEMO101", "Demo School", "", "DemoLMS"),
    ("demo-12", "2026-12-10 08:30", "Demo Course Office", "bscourse@example.edu",
     "[1st Attendance Warning] DEMO101 – Student Demo",
     "Our records show that you have missed 2 sessions of DEMO101. According to the course attendance policy, students who miss more than 3 sessions will fail the course. Please contact the course office as soon as possible to verify the record. From now on, please complete both face-recognition check-ins in every class.\n\nDemo Course Office",
     "course", 5, "考勤警告",
     "DEMO101 第一次考勤警告：已缺 2 节，缺课超过 3 节将不及格，请尽快联系课程办公室核实。",
     "立即联系课程办公室核实缺课记录，之后每节课人脸打卡两次", True,
     [],
     "DEMO101", "Demo Course Office", "", "邮件回复"),
    ("demo-13", "2026-12-10 20:10", "Lihua", "mia.lee@example.edu",
     "Re: Group project catch-up",
     "Hey! Could we do a quick call on Friday at 8 pm to split the slides for our group presentation? Let me know if that works for you.\n\nLihua",
     "personal", 3, "小组沟通",
     "组员 Lihua 提议周五晚 8 点线上讨论小组展示分工，请回复确认时间。",
     "回复 Lihua 确认周五讨论时间", True,
     [],
     "", "", "", ""),
    ("demo-14", "2026-12-09 17:45", "Demo Programme Office", "programme.office@example.edu",
     "New Marketing Internship – Sample Agency",
     "Sample Agency is hiring a marketing intern for January to June 2027. Applications close on 15 December 2026, 23:59. Please send your CV and a short cover note to careers@example.edu.\n\nDemo Programme Office",
     "career", 4, "实习机会",
     "Sample Agency 招聘 2027 年 1–6 月市场实习生，12 月 15 日 23:59 前投递简历。",
     "12月15日 23:59 前投递简历", True,
     [("2026-12-15 23:59", "apply by 15 December 2026, 23:59")],
     "", "Sample Agency", "Marketing Intern", "邮件投递"),
    ("demo-15", "2026-12-09 11:30", "Demo Career Centre", "career@example.edu",
     "[Career Workshop] Mandatory Session: Case Interview Bootcamp",
     "A reminder that the Case Interview Bootcamp is a mandatory session for students who have registered. Registration closes at 18:00 on 9 December 2026.\n\nDemo Career Centre",
     "career", 4, "职业工作坊",
     "职业发展中心案例面试训练营：12 月 9 日 18:00 报名截止。",
     "尽快报名并参加 Case Interview Bootcamp", True,
     [("2026-12-09 18:00", "register by 18:00 on 9 December 2026")],
     "", "Demo Career Centre", "", ""),
    ("demo-16", "2026-12-09 09:20", "Demo Career Centre", "career@example.edu",
     "[CDT Event] Register Now | Shenzhen Demo Trek (8 December 2026)",
     "Join our Shenzhen Demo Trek on 8 December 2026. The coach departs at 08:10 from the campus. Please register as soon as possible and confirm your attendance.\n\nDemo Career Centre",
     "career", 4, "企业参访",
     "12 月 8 日深圳企业参访：走访科技公司并当天往返，需提前报名。",
     "尽快报名并确认深圳参访行程", True,
     [("2026-12-08 08:10", "coach departs at 08:10 on 8 December 2026")],
     "", "Demo Career Centre", "", "Demo Portal"),
    ("demo-17", "2026-12-08 16:00", "Demo Programme Office", "programme.office@example.edu",
     "REMINDER: DEMO Add-Drop Period C & Updated Teaching Plan",
     "A reminder that Add-Drop Period C closes at 10:00 on 8 December 2026. Late requests will not be accepted. Please check the updated teaching plan attached.\n\nDemo Programme Office",
     "course", 4, "选课注册",
     "DEMO 加退选 C 阶段 12 月 8 日 10:00 截止，逾期不受理，并附更新教学计划。",
     "如需调课，12月8日10:00 前完成加退选", True,
     [("2026-12-08 10:00", "Add-Drop closes at 10:00 on 8 December 2026")],
     "", "Demo Programme Office", "", "Demo Portal"),
    ("demo-18", "2026-12-08 14:30", "Demo Registry", "registry@example.edu",
     "Important: Schedule Your Photo Session for Face Recognition",
     "All new students are required to book a photo session for the campus face-recognition access card. Bookings close on 8 December 2026.\n\nDemo Registry",
     "admin", 4, "照片采集",
     "请于 12 月 8 日前预约现场照片采集，用于校园人脸识别门禁。",
     "12月8日前预约校园卡照片采集", True,
     [("2026-12-08 23:59", "book by 8 December 2026")],
     "", "Demo Registry", "", ""),
    ("demo-19", "2026-12-07 10:00", "Teacher Wang", "carol.chen@example.edu",
     "DEMO201 Digital Marketing – Group project briefing",
     "Hi everyone,\n\nPlease form your group for the DEMO201 group project by 7 December 2026 and register it on DemoLMS. The project brief is now available in the course folder.\n\nTeacher Wang",
     "course", 4, "分组通知",
     "DEMO201 小组作业说明已上传，须于 12 月 7 日前完成分组。",
     "确认 DEMO201 小组成员并在 DemoLMS 登记", True,
     [("2026-12-07 23:59", "form your group by 7 December 2026")],
     "DEMO201", "", "", "DemoLMS"),
    ("demo-20", "2026-12-05 12:10", "Demo Course Office", "course.office@example.edu",
     "Welcome to DEMO102 Service Management",
     "Welcome to DEMO102 Service Management. Classes run on Wednesdays and Saturdays from 2 December 2026, 14:00–17:00, in room ATC-B4. Please read Case 1 before the first session.\n\nDemo Course Office",
     "course", 4, "课程通知",
     "DEMO102 开课：12 月 2 日起周三、周六 14:00–17:00，教室 ATC-B4；课前请阅读 Case 1。",
     "课前阅读 Case 1", False,
     [],
     "DEMO102", "Demo School", "", "DemoLMS"),
    ("demo-21", "2026-12-04 18:00", "Demo Enrichment", "enrich@example.edu",
     "Enrich@Demo: AI & the Future of Work – Online Talk",
     "Join our online talk on 9 December 2026 at 19:00 via DemoMeet to discuss how AI is reshaping the future of work. Please register by 12:00 noon on 9 December 2026.\n\nDemo Enrichment",
     "event", 4, "讲座",
     "12 月 9 日 19:00 DemoMeet 线上讲座：AI 对未来工作的影响，需提前报名。",
     "报名参加 AI 与未来工作线上讲座", True,
     [("2026-12-09 12:00", "register by 12:00 noon, 9 December 2026")],
     "", "Demo Enrichment", "", "DemoMeet"),
    ("demo-22", "2026-12-03 11:00", "Demo Arts", "arts@example.edu",
     "Winter Concert 2026 – Ticket Booking",
     "The annual Winter Concert will take place on 20 December 2026 in the Grand Hall. Ticket booking closes on 17 December 2026, 23:59.\n\nDemo Arts",
     "event", 3, "活动报名",
     "12 月 20 日校园冬季音乐会开放订票，12 月 17 日 23:59 截止。",
     "12月17日前预订冬季音乐会门票", True,
     [("2026-12-17 23:59", "booking closes 17 December 2026, 23:59")],
     "", "Demo Arts", "", ""),
    ("demo-23", "2026-12-02 15:00", "Demo Entrepreneurship Centre", "ec@example.edu",
     "Fireside Chat with Startup Founders",
     "Hear from three alumni founders about their first year of building a company. 18 December 2026, 18:30, at the Innovation Hub. Please register by 18:00 on 15 December 2026.\n\nDemo Entrepreneurship Centre",
     "event", 4, "讲座",
     "12 月 18 日 18:30 创业校友炉边谈话，12 月 15 日 18:00 报名截止。",
     "12月15日前报名炉边谈话", True,
     [("2026-12-15 18:00", "register by 18:00, 15 December 2026")],
     "", "Demo Entrepreneurship Centre", "", ""),
    ("demo-24", "2026-12-01 09:00", "Demo Registry", "registry@example.edu",
     "Important reminder: Student Visa Renewal",
     "Your student visa expires soon. Please submit the renewal application to the Immigration Department and upload the acknowledgement slip to the Demo Portal before 31 December 2026.\n\nDemo Registry",
     "admin", 5, "签证提醒",
     "学生签证到期提醒：请在 12 月 31 日前向入境处提交续签申请，并上传回执。",
     "12月31日前提交签证续签申请并上传回执", True,
     [("2026-12-31", "submit before 31 December 2026")],
     "", "Demo Registry", "", "Demo Portal"),
    ("demo-25", "2026-11-30 08:00", "Demo Bookstore", "bookstore@example.edu",
     "Your order has shipped",
     "Your order #A1029 has been shipped and should arrive within 2–3 working days. You can track it from your account page.",
     "noise", 1, "订阅通知",
     "校园书店已寄出你订购的教材，预计 2–3 个工作日送达。",
     "", False, [],
     "", "", "", ""),
    ("demo-26", "2026-11-29 10:30", "DemoLMS", "no-reply@moodle.example.edu",
     "Reminder: Complete your course evaluation",
     "The end-of-term course evaluation is now open. Please complete it by 19 December 2026, 23:59. Your feedback is anonymous.\n\nDemoLMS",
     "course", 3, "课程评价",
     "期末课程评价已开放，请于 12 月 19 日 23:59 前完成。",
     "12月19日前完成课程评价", True,
     [("2026-12-19 23:59", "evaluation closes on 19 December 2026")],
     "", "", "", "DemoLMS"),
    ("demo-27", "2026-11-28 19:00", "Xiaoming", "sam.wong@example.edu",
     "Thanks for helping with our survey!",
     "Thank you so much for filling in our course survey — it really helped. No reply needed.\n\nXiaoming",
     "personal", 2, "感谢",
     "同学 Xiaoming 感谢你帮忙填写课程问卷，无需回复。",
     "", False, [],
     "", "", "", ""),
    ("demo-28", "2026-11-27 11:00", "Demo Student Affairs", "sa-news@example.edu",
     "Weekly Notice from Demo Student Affairs (Week 12)",
     "This week: hall activities, sports course registration and mental-health support sessions. See the full notice for times and links.",
     "noise", 1, "周报",
     "学生事务处第 12 周周报：宿舍活动、体育课程报名与心理健康支持。",
     "", False, [],
     "", "", "", ""),
    ("demo-29", "2026-11-26 14:25", "Demo Programme Office", "programme.office@example.edu",
     "Call for Applications: Dean's List 2026-27",
     "Applications for the Dean's List 2026-27 are now open. Applications closed at 12:00 noon on 8 October 2026.\n\nDemo Programme Office",
     "admin", 4, "项目申请",
     "院长荣誉名单 2026–27 开放申请，已于 10 月 8 日截止。",
     "查看申请资格与材料要求", True,
     [("2026-10-08 12:00", "applications close at 12:00 noon on 8 October 2026")],
     "", "Demo Programme Office", "", "Email"),
    ("demo-30", "2026-11-25 09:00", "Library", "library@example.edu",
     "Library & Learning Commons – New Semester Guide",
     "Opening hours, discussion room booking and database access for the new semester are summarised in this guide.",
     "noise", 2, "校园服务",
     "图书馆新学期指南：开馆时间、讨论室预约与数据库使用说明。",
     "", False, [],
     "", "", "", ""),
    ("demo-31", "2026-12-08 18:00", "Teacher Li", "priya.nair@example.edu",
     "DEMO102 – Pre-class survey (5 minutes)",
     "Dear students,\n\nPlease complete the short pre-class survey before our next session. It takes about 5 minutes and will be used to organise the group discussion.\n\nTeacher Li",
     "course", 3, "课前问卷",
     "DEMO102 课前问卷（约 5 分钟）请在下次课前完成，用于课堂分组讨论。",
     "下次上课前完成 DEMO102 课前问卷", True,
     [],
     "DEMO102", "Demo School", "", "DemoLMS"),
]

OVERVIEWS = {
    "daily": {
        "headline": "两项今天截止，出勤警告待核实",
        "overview": "今天最要紧的是 23:59 前投出 Acme Demo Retail 市场实习简历，以及 12:00 前在 Demo Portal 报名 Example Logistics 企业参访；另外，DEMO101 的出勤警告请尽快联系课程办公室核实。",
    },
    "weekly": {
        "headline": "先清今天的两项截止，再安排本周课程任务",
        "overview": "今天 23:59 前投递 Acme Demo Retail 市场实习，12:00 前报名 Example Logistics 参访；本周还有 DEMO102 Case 2 小组分享（12 月 16 日）与 Capstone 说明会报名。DEMO101 的出勤警告尚未处理，建议优先核实。",
    },
}


def build():
    inbox = []
    bodies_dir = os.path.join(HERE, "bodies")
    os.makedirs(bodies_dir, exist_ok=True)
    entries = {}
    for (mid, ts, sname, saddr, subject, body, cat, imp, kind, summary, action,
         action_required, deadlines, code, org, role, channel) in M:
        dt = datetime.strptime(ts, "%Y-%m-%d %H:%M").replace(tzinfo=HKT)
        preview = body.replace("\n", " ")[:150]
        inbox.append({
            "Id": mid,
            "Subject": subject,
            "From": {"EmailAddress": {"Name": sname, "Address": saddr}},
            "ToRecipients": [{"EmailAddress": {"Name": "Demo Student", "Address": ME}}],
            "CcRecipients": [],
            "ReceivedDateTime": rfc(dt),
            "BodyPreview": preview,
            "HasAttachments": False,
            "IsRead": mid not in ("demo-07", "demo-12"),
            "Importance": "normal",
            "ConversationId": "conv-" + mid,
            "WebLink": "https://outlook.example.edu/owa/?ItemID=" + mid,
        })
        with open(os.path.join(bodies_dir, mid + ".json"), "w", encoding="utf-8") as f:
            json.dump({"id": mid, "text": body}, f, ensure_ascii=False)

        # 与 LLMService.signature(for:) 完全一致：cleanSubject + "\n" + body.prefix(5000)
        clean_subject = subject.replace("\n", " ").replace("\r", "").strip()
        sig = hashlib.sha256((clean_subject + "\n" + body[:5000]).encode("utf-8")).hexdigest()
        result = {
            "id": mid,
            "category": cat,
            "importance": imp,
            "kind": kind,
            "summary": summary,
            "action": action,
            "action_required": action_required,
            "deadlines": [{"date": d, "raw": raw} for d, raw in deadlines],
            "course_code": code,
            "org": org,
            "role": role,
            "channel": channel,
            "link": "",
        }
        entries[mid] = {"signature": sig, "result": result}

    with open(os.path.join(HERE, "inbox.json"), "w", encoding="utf-8") as f:
        json.dump(inbox, f, ensure_ascii=False, indent=1)

    gen = (DEMO_NOW - datetime(2001, 1, 1, tzinfo=timezone.utc)).total_seconds()
    cache = {
        "version": 2,
        "promptVersion": "taxonomy-2026-12-v2",
        "model": "DeepSeek-V4.1-Flash-1017",
        "endpoint": "https://api.hku.hk/foundry/student/models/chat/completions",
        "entries": entries,
        "overviews": {
            kind: {
                "signature": "demo",
                "headline": ov["headline"],
                "overview": ov["overview"],
                "generatedAt": gen,
            }
            for kind, ov in OVERVIEWS.items()
        },
    }
    with open(os.path.join(HERE, "llm-demo-cache.json"), "w", encoding="utf-8") as f:
        json.dump(cache, f, ensure_ascii=False, indent=1)

    print("wrote", len(inbox), "demo mails to", HERE)


if __name__ == "__main__":
    build()
