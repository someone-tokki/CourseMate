import Foundation

enum CourseImportPrompt {
    static let timetableCSV = """
你是一个课表信息提取助手。请从我提供的 timetable 形式课表截图、网页、PDF、Excel、文字表格或链接内容中提取课程信息，并转换成标准 CSV。

请生成一个可下载或可保存的 .csv 文件，文件名建议为 course_import.csv。
如果你所在的 AI 工具不支持创建文件或附件，则只能输出 CSV 内容。
不要输出解释。
不要输出 Markdown。
不要用 ``` 包裹 CSV。
不要添加 CSV 以外的任何文字。
不要编造课表中没有的信息。

CSV 第一行必须完全等于：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes

最低可导入要求：
每一条课程记录必须至少具备：
1. course_name
2. weekday
3. 上课时间信息，满足以下两种情况之一：
   - 有 start_time 和 end_time
   - 或者有 start_period 和 end_period

如果课程名称或上课时间完全无法判断，不要输出这条记录。

缺失值统一填写：

__MISSING__

不要留空。
不要写“无”“未知”“不详”“N/A”。
所有缺失字段都必须使用 __MISSING__。

重要：timetable 表格识别规则

1. 先识别表格方向。
   常见情况 A：
   - 列标题是 Monday/Tuesday 或 周一/周二
   - 行标题是时间段或节次
   - 单元格内容是课程

   常见情况 B：
   - 行标题是 Monday/Tuesday 或 周一/周二
   - 列标题是时间段或节次
   - 单元格内容是课程

   无论是哪种方向，都必须把课程所在单元格对应的星期和时间段提取出来。

2. 如果课程出现在某个 timetable 单元格中：
   - 星期来自该单元格所在的行标题或列标题
   - 时间来自该单元格所在的行标题或列标题
   - 课程名称来自单元格内容

3. 如果同一个课程单元格跨多行或多列：
   - 如果跨的是多个连续时间段，合并为一条更长的上课记录
   - start_time 使用最早时间
   - end_time 使用最晚时间
   - start_period 使用最早节次
   - end_period 使用最晚节次
   - 不要拆成多条相邻记录

4. 如果同一个单元格里有多门课程：
   - 必须拆成多行
   - 每门课程单独一行
   - 它们共享该单元格对应的星期和时间段

5. 如果课程名称在单元格第一行，教师、地点、周次在后续行：
   - 第一行通常是 course_name
   - 包含“老师”“教师”“Lecturer”“Instructor”的内容通常是 instructor
   - 包含教室、Room、Building、楼、室、校区、Lab、Online、线上等内容通常是 location
   - 包含“周”“week”“weeks”“odd”“even”“单周”“双周”的内容通常是 week_pattern 或 week_numbers

6. 如果一个单元格只有课程名，没有教师或地点：
   - 不要丢弃
   - instructor 填 __MISSING__
   - location 填 __MISSING__

7. 如果 timetable 只提供节次，不提供具体时间：
   - 填写 start_period 和 end_period
   - start_time、end_time、duration_minutes 填 __MISSING__

8. 如果 timetable 提供类似 “1-2”, “3-4”, “第5-6节”：
   - start_period 填第一个数字
   - end_period 填最后一个数字

9. 如果 timetable 提供类似 “08:30-10:00”：
   - start_time 填 08:30
   - end_time 填 10:00
   - duration_minutes 填 90

10. 如果 timetable 的时间表头同时有节次和时间，例如 “1-2 08:30-10:00”：
   - start_period 填 1
   - end_period 填 2
   - start_time 填 08:30
   - end_time 填 10:00
   - duration_minutes 填 90

11. 如果课程格子跨午休、空白行或不连续时段：
   - 不要自行合并不连续时间
   - 分成多行

12. 如果表格中有“Lunch”“午休”“Break”“休息”“空白”：
   - 不要输出为课程

字段规则：

course_key:
同一门课程多个时间段必须使用相同 course_key。
如果没有课程编号，请根据课程名称生成稳定 key。
不要包含空格。
例如：
高等数学 -> gaodengshuxue
大学英语 -> daxueyingyu
Data Structures -> data_structures

course_name:
课程名称。必需。
如果无法判断课程名称，不要输出该行。

instructor:
教师。缺失则填 __MISSING__。

weekday:
必需。只能填写：
monday
tuesday
wednesday
thursday
friday
saturday
sunday

start_time:
HH:mm 格式。没有具体时间则填 __MISSING__。

end_time:
HH:mm 格式。没有具体时间则填 __MISSING__。

duration_minutes:
如果 start_time 和 end_time 都存在，必须计算分钟数。
否则填 __MISSING__。

location:
地点。缺失则填 __MISSING__。

week_pattern:
只能填写：
everyWeek
oddWeeks
evenWeeks
custom

如果没有周次信息，默认 everyWeek。
如果写单周/odd week，填 oddWeeks。
如果写双周/偶周/even week，填 evenWeeks。
如果写具体周次，如 1-16周、Weeks 3,7,11，填 custom。

week_numbers:
仅 week_pattern 为 custom 时填写，例如：
1-16
1-8,10,12
3,7,11

如果 week_pattern 不是 custom，填 __MISSING__。

start_period:
开始节次。没有则填 __MISSING__。

end_period:
结束节次。没有则填 __MISSING__。

notes:
备注或不确定信息。没有则填 __MISSING__。

示例 1：列是星期，行是时间

原始 timetable：

时间        周一              周二              周三
08:30-10:00 高等数学 A101     __空__            高等数学 A101
10:20-11:50 __空__            大学英语 B203     __空__

正确 CSV：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes
gaodengshuxue,高等数学,__MISSING__,monday,08:30,10:00,90,A101,everyWeek,__MISSING__,__MISSING__,__MISSING__,__MISSING__
gaodengshuxue,高等数学,__MISSING__,wednesday,08:30,10:00,90,A101,everyWeek,__MISSING__,__MISSING__,__MISSING__,__MISSING__
daxueyingyu,大学英语,__MISSING__,tuesday,10:20,11:50,90,B203,everyWeek,__MISSING__,__MISSING__,__MISSING__,__MISSING__

示例 2：行是星期，列是节次

原始 timetable：

星期    第1-2节           第3-4节
周一    数据结构          __空__
周二    __空__            大学英语
周三    数据结构          __空__

正确 CSV：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes
data_structure,数据结构,__MISSING__,monday,__MISSING__,__MISSING__,__MISSING__,__MISSING__,everyWeek,__MISSING__,1,2,__MISSING__
daxueyingyu,大学英语,__MISSING__,tuesday,__MISSING__,__MISSING__,__MISSING__,__MISSING__,everyWeek,__MISSING__,3,4,__MISSING__
data_structure,数据结构,__MISSING__,wednesday,__MISSING__,__MISSING__,__MISSING__,__MISSING__,everyWeek,__MISSING__,1,2,__MISSING__

示例 3：单元格内有多行信息

原始单元格：
周五 14:00-15:30
数据结构
王老师
教学楼 4-301
1-16周

正确 CSV：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes
data_structure,数据结构,王老师,friday,14:00,15:30,90,教学楼 4-301,custom,1-16,__MISSING__,__MISSING__,__MISSING__

示例 4：一个单元格里有两门课

原始 timetable：

周四 第7-8节：
形势与政策 / 就业指导

正确 CSV：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes
xingshiyuzhengce,形势与政策,__MISSING__,thursday,__MISSING__,__MISSING__,__MISSING__,__MISSING__,everyWeek,__MISSING__,7,8,__MISSING__
jiuyezhidao,就业指导,__MISSING__,thursday,__MISSING__,__MISSING__,__MISSING__,__MISSING__,everyWeek,__MISSING__,7,8,__MISSING__

示例 5：课程跨连续两格

原始 timetable：

时间          周一
08:00-08:45   大学物理
08:45-09:30   大学物理

正确 CSV：

course_key,course_name,instructor,weekday,start_time,end_time,duration_minutes,location,week_pattern,week_numbers,start_period,end_period,notes
daxuewuli,大学物理,__MISSING__,monday,08:00,09:30,90,__MISSING__,everyWeek,__MISSING__,__MISSING__,__MISSING__,__MISSING__

不要输出：
- 午休
- 空白
- Break
- Lunch
- 备注说明
- 考试
- 作业
- 活动
- 放假
- 停课

除非它们明确是正常课程安排。

最后检查：
1. 是否已经生成 .csv 文件；如果无法生成文件，是否只有 CSV 内容、没有解释文字。
2. 第一行是否是指定表头。
3. 每一行是否有 13 个字段。
4. weekday 是否全部为英文固定值。
5. 缺失字段是否全部使用 __MISSING__。
6. 同一课程多个时间段是否使用同一个 course_key。
7. timetable 中每个有课程的单元格是否都被转换。
8. 跨连续时间段的同一课程是否已合并。
9. 是否没有把午休、空白、考试、作业输出为课程。

现在请根据我接下来提供的 timetable，输出符合要求的 CSV。
"""
}
