import { randomUUID } from "node:crypto";
import type {
  IntegrityRow,
  MaterialKind,
  MaterialSource,
  Overview,
  Section,
  SectionStudent,
  TeachingMaterial,
} from "@edtech/shared";
import {
  assignments as seedAssignments,
  calendarEvents as seedCalendarEvents,
  channels as seedChannels,
  courses as seedCourses,
  messages as seedMessages,
  submissions as seedSubmissions,
  users as seedUsers,
} from "./memory";
import { MIGRATIONS } from "./migrations";

// ============================================
// Types
// ============================================

export type { MaterialKind, MaterialSource, Section, SectionStudent, TeachingMaterial };

export type Role = "student" | "teacher" | "admin";

export interface User {
  id: string;
  displayName: string;
  email: string;
  phone: string;
  role: Role;
  courseIds: string[];
  passwordHash?: string;
  isPhoneVerified?: boolean;
  isActive?: boolean;
  createdAt: string;
}

export interface Course {
  id: string;
  title: string;
  code: string;
  teacherId: string;
  studentIds: string[];
  term: string;
  createdAt: string;
}

export interface College {
  id: string;
  name: string;
  shortName: string;
  createdAt: string;
}

export type DepartmentCategory =
  | "3 Years"
  | "2 Years"
  | "6 Months"
  | "2 Years Paramedical";

export interface Department {
  id: string;
  collegeId: string;
  name: string;
  code: string;
  category: DepartmentCategory;
  durationMonths: number;
  createdAt: string;
}

export type AssignmentStatus = "draft" | "open" | "closed";
export type SubmissionStatus =
  | "pending"
  | "submitted"
  | "graded"
  | "late"
  | "missing";

export interface Attachment {
  id: string;
  fileName: string;
  mimeType: string;
  sizeBytes: number;
  url: string;
}

export interface Assignment {
  id: string;
  courseId: string;
  title: string;
  brief: string;
  dueAt: string;
  status: AssignmentStatus;
  createdAt: string;
}

export interface Submission {
  id: string;
  assignmentId: string;
  studentId: string;
  status: SubmissionStatus;
  submittedAt: string | null;
  attachments: Attachment[];
  grade: number | null;
  effortScore: number | null;
}

export type CalendarEventKind =
  | "assignment"
  | "quiz"
  | "class"
  | "institution";

export interface CalendarEvent {
  id: string;
  courseId: string | null;
  departmentId?: string | null;
  /** The assignment whose deadline this event mirrors, if any. */
  assignmentId: string | null;
  title: string;
  kind: CalendarEventKind;
  startsAt: string;
  endsAt: string | null;
}

export type ChatChannelKind = "announcement" | "discussion";

export interface ChatChannel {
  id: string;
  courseId: string;
  name: string;
  kind: ChatChannelKind;
  memberIds: string[];
}

export interface ChatMessage {
  id: string;
  channelId: string;
  authorId: string;
  body: string;
  sentAt: string;
}

export type TelemetryEventType =
  | "keystroke"
  | "cursor"
  | "paste"
  | "focus"
  | "blur"
  | "ai_tab_switch";

export interface TelemetryEvent {
  id: string;
  sessionId: string;
  assignmentId: string;
  studentId: string;
  type: TelemetryEventType;
  occurredAt: string;
  payload: Record<string, number | string | boolean>;
}

export interface SignedTelemetryBatch {
  batchId: string;
  studentId: string;
  assignmentId: string;
  events: TelemetryEvent[];
  clientSignature: string;
  clientPublicKey: string;
  createdAt: string;
}

export interface EffortScore {
  sessionId: string;
  assignmentId: string;
  studentId: string;
  score: number;
  keystrokes: number;
  pastes: number;
  pasteVolume: number;
  aiTabSwitches: number;
  activeSeconds: number;
  computedAt: string;
}

export type IntegrityFlag =
  | "none"
  | "large_paste"
  | "ai_tab_switch"
  | "low_typing_ratio"
  | "telemetry_gap";

export interface IntegrityReport {
  submissionId: string | null;
  assignmentId: string;
  studentId: string;
  effortScore: EffortScore;
  flags: IntegrityFlag[];
  replayAvailable: boolean;
  generatedAt: string;
}

export interface ApiError {
  error: { code: string; message: string };
}

export interface ApiResponse<T> {
  data: T;
}

export interface AttendanceRecord {
  id: string;
  courseId: string;
  studentId: string;
  date: string;
  status: "present" | "absent" | "late" | "excused";
  markedBy: string;
  notes: string;
  createdAt: string;
}

export interface TeacherNote {
  id: string;
  courseId: string;
  bookName: string;
  courseCode: string;
  title: string;
  content: string;
  authorId: string;
  createdAt: string;
  updatedAt: string;
}

export interface StudentDepartment {
  id: string;
  studentId: string;
  departmentId: string;
  enrolledAt: string;
  enrolledBy: string;
  year: number | null;
  sectionId: string | null;
}

export interface SmsCode {
  id: string;
  phone: string;
  code: string;
  expiresAt: string;
  createdAt?: string;
}

// ============================================
// In-memory state
// ============================================

export type Row = Record<string, any>;

interface IntegrityFlagRow {
  studentId: string;
  assignmentId: string;
  flags: IntegrityFlag[];
}

export interface Tables {
  users: Row[];
  courses: Row[];
  colleges: Row[];
  departments: Row[];
  assignments: Row[];
  submissions: Row[];
  calendar_events: Row[];
  chat_channels: Row[];
  chat_messages: Row[];
  telemetry_batches: SignedTelemetryBatch[];
  effort_scores: EffortScore[];
  integrity_flags: IntegrityFlagRow[];
  sms_verification_codes: Row[];
  attendance_records: Row[];
  teacher_notes: Row[];
  student_departments: Row[];
  sections: Row[];
  teaching_materials: Row[];
  schema_version: Row[];
}

function emptyTables(): Tables {
  return {
    users: [],
    courses: [],
    colleges: [],
    departments: [],
    assignments: [],
    submissions: [],
    calendar_events: [],
    chat_channels: [],
    chat_messages: [],
    telemetry_batches: [],
    effort_scores: [],
    integrity_flags: [],
    sms_verification_codes: [],
    attendance_records: [],
    teacher_notes: [],
    student_departments: [],
    sections: [],
    teaching_materials: [],
    schema_version: [],
  };
}

let db: Tables = emptyTables();

let initialized = false;

const DEMO_PASSWORD_HASH =
  "scrypt$d61d8f46ce5212d0de626f54910fe3e1$2af1ee96671aaf94237605c177e50fb6bd0fa9ef4c4ca6543e01afc7b716036d450f753153cb14e3d94a2148e3002d4bac56b8df93e82a60cec5c52a6b7ed2a3";

const COLLEGE_ROW = {
  id: "col-cttc",
  name: "Christian Technical Training Center",
  short_name: "CTTC",
  created_at: "2026-01-01T00:00:00Z",
};

const DEPARTMENT_ROWS: Array<{
  id: string;
  name: string;
  code: string;
  category: DepartmentCategory;
  duration_months: number;
}> = [
  { id: "dept-arc", name: "Architecture", code: "ARC", category: "3 Years", duration_months: 36 },
  { id: "dept-civ", name: "Civil Engineering Technology", code: "CIV", category: "3 Years", duration_months: 36 },
  { id: "dept-cit", name: "Computer Info Tech.", code: "CIT", category: "3 Years", duration_months: 36 },
  { id: "dept-eee", name: "Electrical Technology", code: "EEE", category: "3 Years", duration_months: 36 },
  { id: "dept-ece", name: "Electronics Technology", code: "ECE", category: "3 Years", duration_months: 36 },
  { id: "dept-mec", name: "Mechanical", code: "MEC", category: "3 Years", duration_months: 36 },
  { id: "dept-adm", name: "Auto & Diesel Mechanic", code: "ADM", category: "2 Years", duration_months: 24 },
  { id: "dept-dft", name: "Drafting Civil", code: "DFT", category: "2 Years", duration_months: 24 },
  { id: "dept-elc", name: "Electrician", code: "ELC", category: "2 Years", duration_months: 24 },
  { id: "dept-cnc", name: "CNC Programmer", code: "CNC", category: "6 Months", duration_months: 6 },
  { id: "dept-mac", name: "Machinist", code: "MAC", category: "6 Months", duration_months: 6 },
  { id: "dept-aec", name: "Auto Electrician", code: "AEC", category: "6 Months", duration_months: 6 },
  { id: "dept-ott", name: "FSc. Operation Theatre Technology", code: "OTT", category: "2 Years Paramedical", duration_months: 24 },
  { id: "dept-rad", name: "FSc. Radiography & Medical Imaging Technology", code: "RAD", category: "2 Years Paramedical", duration_months: 24 },
  { id: "dept-mlt", name: "FSc. Medical Laboratory Technology", code: "MLT", category: "2 Years Paramedical", duration_months: 24 },
  { id: "dept-dsp", name: "FSc. Dispensing Technology", code: "DSP", category: "2 Years Paramedical", duration_months: 24 },
  { id: "dept-ane", name: "Anesthesia Technician", code: "ANE", category: "2 Years Paramedical", duration_months: 24 },
  { id: "dept-pht", name: "Public Health Technician", code: "PHT", category: "2 Years Paramedical", duration_months: 24 },
];

function nowISO() {
  return new Date().toISOString();
}

/**
 * An error shaped like the `pg` driver's constraint violations, so the API maps
 * it exactly as it maps Postgres (23505 -> 409 CONFLICT, 23503 -> 400).
 */
function constraintError(code: "23505" | "23503", message: string): Error & { code: string } {
  return Object.assign(new Error(message), { code });
}

/** Like the partial unique indexes users_email_unique / users_phone_unique. */
function assertUniqueContact(email: string | undefined, phone: string | undefined, userId: string) {
  for (const [column, value] of [
    ["email", email],
    ["phone", phone],
  ] as const) {
    if (!value) continue;
    if (db.users.some((row) => row.id !== userId && row[column] === value)) {
      throw constraintError(
        "23505",
        `duplicate key value violates unique constraint "users_${column}_unique"`,
      );
    }
  }
}

/** Like a foreign key: the referenced row must exist. */
function assertReference(
  table: "users" | "courses" | "colleges" | "departments" | "sections",
  id: string | null | undefined,
  constraint: string,
) {
  if (id === null || id === undefined) return;
  if (!db[table].some((row) => row.id === id)) {
    throw constraintError(
      "23503",
      `insert or update violates foreign key constraint "${constraint}"`,
    );
  }
}

function daysAgo(days: number) {
  return new Date(Date.now() - days * 86_400_000).toISOString();
}

function parseJson<T>(value: unknown, fallback: T): T {
  if (value === null || value === undefined) return fallback;
  if (typeof value !== "string") return value as T;
  try {
    return JSON.parse(value) as T;
  } catch {
    return fallback;
  }
}

function normDate(value: unknown): string | null {
  if (!value || typeof value !== "string") return (value as string | null) ?? null;
  if (value.includes("T")) return value;
  return `${value.replace(" ", "T")}Z`;
}

// ============================================
// Initialization
// ============================================

/** Demo seed data as snake_case rows. Column names match the Postgres schema,
 *  so the same rows seed both the in-memory store and a fresh database. */
export interface SeedOptions {
  /** scrypt hash for every seeded account (default: the public demo password). */
  passwordHash?: string;
  /** Login email for the seeded admin account. */
  adminEmail?: string;
}

export function buildSeedRows(options: SeedOptions = {}): Tables {
  const db = emptyTables();
  db.users = seedUsers.map((user) => ({
    id: user.id,
    display_name: user.displayName,
    email: user.role === "admin" && options.adminEmail ? options.adminEmail : user.email,
    phone: user.phone,
    role: user.role,
    course_ids: JSON.stringify(user.courseIds),
    password_hash: options.passwordHash ?? DEMO_PASSWORD_HASH,
    is_phone_verified: 1,
    created_at: user.createdAt,
  }));

  db.courses = seedCourses.map((course) => ({
    id: course.id,
    title: course.title,
    code: course.code,
    teacher_id: course.teacherId,
    student_ids: JSON.stringify(course.studentIds),
    term: course.term,
    created_at: course.createdAt,
  }));

  db.assignments = seedAssignments.map((assignment) => ({
    id: assignment.id,
    course_id: assignment.courseId,
    title: assignment.title,
    brief: assignment.brief,
    due_at: assignment.dueAt,
    status: assignment.status,
    created_at: assignment.createdAt,
  }));

  db.submissions = seedSubmissions.map((submission) => ({
    id: submission.id,
    assignment_id: submission.assignmentId,
    student_id: submission.studentId,
    status: submission.status,
    submitted_at: submission.submittedAt,
    attachments: JSON.stringify(submission.attachments),
    grade: submission.grade,
    effort_score: submission.effortScore,
    created_at: submission.submittedAt ?? nowISO(),
  }));

  db.calendar_events = seedCalendarEvents.map((event) => ({
    id: event.id,
    course_id: event.courseId,
    department_id: null,
    title: event.title,
    kind: event.kind,
    starts_at: event.startsAt,
    ends_at: event.endsAt,
  }));

  db.chat_channels = seedChannels.map((channel) => ({
    id: channel.id,
    course_id: channel.courseId,
    name: channel.name,
    kind: channel.kind,
    member_ids: JSON.stringify(channel.memberIds),
  }));

  db.chat_messages = seedMessages.map((message) => ({
    id: message.id,
    channel_id: message.channelId,
    author_id: message.authorId,
    body: message.body,
    sent_at: message.sentAt,
  }));

  db.colleges = [COLLEGE_ROW];
  db.departments = DEPARTMENT_ROWS.map((department) => ({
    id: department.id,
    college_id: COLLEGE_ROW.id,
    name: department.name,
    code: department.code,
    category: department.category,
    duration_months: department.duration_months,
    created_at: "2026-01-01T00:00:00Z",
  }));

  const today = new Date().toISOString().slice(0, 10);
  db.attendance_records = [
    {
      id: "att-r-1",
      course_id: "c-001",
      student_id: "u-student-1",
      date: today,
      status: "present",
      marked_by: "u-teacher-1",
      notes: "",
      created_at: daysAgo(1),
    },
    {
      id: "att-r-2",
      course_id: "c-001",
      student_id: "u-student-2",
      date: today,
      status: "present",
      marked_by: "u-teacher-1",
      notes: "",
      created_at: daysAgo(1),
    },
    {
      id: "att-r-3",
      course_id: "c-001",
      student_id: "u-student-3",
      date: today,
      status: "absent",
      marked_by: "u-teacher-1",
      notes: "Sick leave",
      created_at: daysAgo(1),
    },
  ];

  db.teacher_notes = [
    {
      id: "note-1",
      course_id: "c-001",
      book_name: "Interaction Design Beyond Human-Computer Interaction",
      course_code: "CIT-301",
      title: "Week 1 Notes: Usability Principles",
      content:
        "Covered Nielsen's 10 heuristics, visibility of system status, and user control. Key takeaway: consistency and standards reduce cognitive load.",
      author_id: "u-teacher-1",
      created_at: daysAgo(5),
      updated_at: daysAgo(5),
    },
    {
      id: "note-2",
      course_id: "c-001",
      book_name: "Don't Make Me Think",
      course_code: "CIT-301",
      title: "Week 2 Notes: Web Navigation Best Practices",
      content:
        "Discussed intuitive navigation, clear labeling, and the importance of the three-click rule for web development interfaces.",
      author_id: "u-teacher-1",
      created_at: daysAgo(3),
      updated_at: daysAgo(3),
    },
  ];

  db.sections = [
    {
      id: "sec-cit-1-a",
      department_id: "dept-cit",
      year: 1,
      name: "A",
      teacher_ids: JSON.stringify(["u-teacher-1"]),
      created_at: daysAgo(30),
    },
    {
      id: "sec-cit-1-b",
      department_id: "dept-cit",
      year: 1,
      name: "B",
      teacher_ids: "[]",
      created_at: daysAgo(30),
    },
  ];

  db.student_departments = [
    {
      id: "sd-001",
      student_id: "u-student-1",
      department_id: "dept-cit",
      enrolled_at: daysAgo(30),
      enrolled_by: "u-admin-1",
      year: 1,
      section_id: "sec-cit-1-a",
    },
    {
      id: "sd-002",
      student_id: "u-student-2",
      department_id: "dept-eee",
      enrolled_at: daysAgo(25),
      enrolled_by: "u-admin-1",
      year: null,
      section_id: null,
    },
    {
      id: "sd-003",
      student_id: "u-student-3",
      department_id: "dept-cit",
      enrolled_at: daysAgo(24),
      enrolled_by: "u-admin-1",
      year: 1,
      section_id: "sec-cit-1-a",
    },
  ];

  db.teaching_materials = [
    {
      id: "mat-001",
      title: "Usability heuristics explained",
      description: "Overview of Nielsen's ten usability heuristics, for week 1.",
      kind: "video",
      source: "link",
      url: "https://www.youtube.com/results?search_query=nielsen+10+usability+heuristics",
      file_name: null,
      content_type: null,
      size_bytes: null,
      course_id: "c-001",
      section_id: null,
      uploaded_by: "u-teacher-1",
      created_at: daysAgo(2),
    },
  ];

  // The in-memory tables mirror the latest Postgres schema.
  db.schema_version = [
    { version: Math.max(...MIGRATIONS.map((migration) => migration.version)), applied_at: nowISO() },
  ];
  return db;
}

function seedDatabase(options: SeedOptions) {
  db = buildSeedRows(options);
}

export async function initDb(options: SeedOptions = {}): Promise<void> {
  if (initialized) return;
  initialized = true;
  seedDatabase(options);
}

// ============================================
// Mappers
// ============================================

function toUser(row: Row): User {
  return {
    id: row.id,
    displayName: row.display_name,
    email: row.email,
    phone: row.phone,
    role: row.role as Role,
    courseIds: parseJson(row.course_ids, []),
    isPhoneVerified: Boolean(row.is_phone_verified),
    // Rows from before migration 2 have no column: active, like its default.
    isActive: row.is_active === undefined || row.is_active === null ? true : Boolean(row.is_active),
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toCourse(row: Row): Course {
  return {
    id: row.id,
    title: row.title,
    code: row.code,
    teacherId: row.teacher_id,
    studentIds: parseJson(row.student_ids, []),
    term: row.term,
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toCollege(row: Row): College {
  return {
    id: row.id,
    name: row.name,
    shortName: row.short_name,
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toDepartment(row: Row): Department {
  return {
    id: row.id,
    collegeId: row.college_id,
    name: row.name,
    code: row.code,
    category: row.category as DepartmentCategory,
    durationMonths: row.duration_months,
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toAssignment(row: Row): Assignment {
  return {
    id: row.id,
    courseId: row.course_id,
    title: row.title,
    brief: row.brief,
    dueAt: normDate(row.due_at) ?? row.due_at,
    status: row.status as AssignmentStatus,
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toSubmission(row: Row): Submission {
  return {
    id: row.id,
    assignmentId: row.assignment_id,
    studentId: row.student_id,
    status: row.status as SubmissionStatus,
    submittedAt: normDate(row.submitted_at),
    attachments: parseJson(row.attachments, []),
    grade: row.grade ?? null,
    effortScore: row.effort_score ?? null,
  };
}

function toCalendarEvent(row: Row): CalendarEvent {
  return {
    id: row.id,
    courseId: row.course_id ?? null,
    departmentId: row.department_id ?? null,
    assignmentId: row.assignment_id ?? null,
    title: row.title,
    kind: row.kind as CalendarEventKind,
    startsAt: normDate(row.starts_at) ?? row.starts_at,
    endsAt: normDate(row.ends_at),
  };
}

function toChannel(row: Row): ChatChannel {
  return {
    id: row.id,
    courseId: row.course_id,
    name: row.name,
    kind: row.kind as ChatChannelKind,
    memberIds: parseJson(row.member_ids, []),
  };
}

function toMessage(row: Row): ChatMessage {
  return {
    id: row.id,
    channelId: row.channel_id,
    authorId: row.author_id,
    body: row.body,
    sentAt: normDate(row.sent_at) ?? row.sent_at,
  };
}

function toAttendanceRecord(row: Row): AttendanceRecord {
  return {
    id: row.id,
    courseId: row.course_id,
    studentId: row.student_id,
    date: row.date,
    status: row.status,
    markedBy: row.marked_by,
    notes: row.notes ?? "",
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

function toTeacherNote(row: Row): TeacherNote {
  return {
    id: row.id,
    courseId: row.course_id,
    bookName: row.book_name,
    courseCode: row.course_code,
    title: row.title,
    content: row.content,
    authorId: row.author_id,
    createdAt: normDate(row.created_at) ?? row.created_at,
    updatedAt: normDate(row.updated_at) ?? row.updated_at,
  };
}

function toStudentDepartment(row: Row): StudentDepartment {
  return {
    id: row.id,
    studentId: row.student_id,
    departmentId: row.department_id,
    enrolledAt: normDate(row.enrolled_at) ?? row.enrolled_at,
    enrolledBy: row.enrolled_by,
    year: row.year ?? null,
    sectionId: row.section_id ?? null,
  };
}

/** A sections row joined with department_name, department_code and student_count. */
function toSection(row: Row): Section {
  return {
    id: row.id,
    departmentId: row.department_id,
    departmentName: row.department_name,
    departmentCode: row.department_code,
    year: Number(row.year),
    name: row.name,
    teacherIds: parseJson<string[]>(row.teacher_ids, []),
    studentCount: Number(row.student_count ?? 0),
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

/** A student_departments row joined with the student's display_name, email and phone. */
function toSectionStudent(row: Row): SectionStudent {
  return {
    id: row.student_id,
    displayName: row.display_name,
    email: row.email,
    phone: row.phone,
    departmentId: row.department_id,
    year: row.year === null || row.year === undefined ? null : Number(row.year),
    sectionId: row.section_id ?? null,
  };
}

/** A teaching_materials row joined with uploaded_by_name. */
function toMaterial(row: Row): TeachingMaterial {
  return {
    id: row.id,
    title: row.title,
    description: row.description ?? "",
    kind: row.kind as MaterialKind,
    source: row.source as MaterialSource,
    url: row.url,
    fileName: row.file_name ?? null,
    contentType: row.content_type ?? null,
    sizeBytes: row.size_bytes === null || row.size_bytes === undefined ? null : Number(row.size_bytes),
    courseId: row.course_id ?? null,
    sectionId: row.section_id ?? null,
    uploadedBy: row.uploaded_by,
    uploadedByName: row.uploaded_by_name ?? "",
    createdAt: normDate(row.created_at) ?? row.created_at,
  };
}

/** Row mappers, shared with the Postgres store (rows use the same columns). */
export const mappers = {
  toUser,
  toCourse,
  toCollege,
  toDepartment,
  toAssignment,
  toSubmission,
  toCalendarEvent,
  toChannel,
  toMessage,
  toAttendanceRecord,
  toTeacherNote,
  toStudentDepartment,
  toSection,
  toSectionStudent,
  toMaterial,
};

// ============================================
// Users
// ============================================

export function getUsers(): User[] {
  return db.users.map(toUser);
}

export function getUser(userId: string): User | undefined {
  const row = db.users.find((user) => user.id === userId);
  return row ? toUser(row) : undefined;
}

export function getUserByPhone(phone: string): User | undefined {
  const row = db.users.find((user) => user.phone === phone);
  return row ? toUser(row) : undefined;
}

export function getUserAuthByPhone(
  phone: string,
): { id: string; passwordHash: string | null } | undefined {
  const row = db.users.find((user) => user.phone === phone);
  return row ? { id: row.id, passwordHash: row.password_hash } : undefined;
}

export function getUserAuthByEmail(
  email: string,
): { id: string; passwordHash: string | null } | undefined {
  const row = db.users.find((user) => user.email === email);
  return row ? { id: row.id, passwordHash: row.password_hash } : undefined;
}

export function createUser(input: {
  id: string;
  displayName: string;
  email: string;
  phone: string;
  role: Role;
  courseIds: string[];
  passwordHash: string;
  isPhoneVerified: number;
  createdAt?: string;
}): User {
  const createdAt = input.createdAt || nowISO();
  if (db.users.some((row) => row.id === input.id)) {
    throw constraintError("23505", 'duplicate key value violates unique constraint "users_pkey"');
  }
  assertUniqueContact(input.email, input.phone, input.id);
  db.users.push({
    id: input.id,
    display_name: input.displayName,
    email: input.email,
    phone: input.phone,
    role: input.role,
    course_ids: JSON.stringify(input.courseIds),
    password_hash: input.passwordHash,
    is_phone_verified: input.isPhoneVerified,
    is_active: true,
    token_version: 0,
    created_at: createdAt,
  });
  return getUser(input.id)!;
}

/**
 * A user plus the token version their bearer tokens must carry. Kept off
 * `User` so it never reaches a response.
 */
export function getSessionUser(userId: string): { user: User; tokenVersion: number } | undefined {
  const row = db.users.find((user) => user.id === userId);
  // Rows from before migration 3 have no column: version 0, like its default.
  return row ? { user: toUser(row), tokenVersion: Number(row.token_version ?? 0) } : undefined;
}

const isActiveAdminRow = (row: Row) => row.role === "admin" && row.is_active !== false;

export type UpdateUserResult = "updated" | "not_found" | "last_admin";

/**
 * Update a user. Refused with "last_admin" (nothing written) when it would
 * demote or deactivate the only active admin; the check and the write are one
 * step, so two concurrent requests cannot both pass it. A new password, a role
 * change or a deactivation bumps the token version, revoking existing tokens.
 */
export function updateUser(
  userId: string,
  updates: Partial<{
    displayName: string;
    email: string;
    phone: string;
    passwordHash: string;
    isPhoneVerified: number;
    role: Role;
    isActive: boolean;
  }>,
): UpdateUserResult {
  const row = db.users.find((user) => user.id === userId);
  if (!row) return "not_found";
  const roleChanged = updates.role !== undefined && updates.role !== row.role;
  const deactivating = updates.isActive === false && row.is_active !== false;
  if (
    isActiveAdminRow(row) &&
    (roleChanged || deactivating) &&
    !db.users.some((other) => other.id !== userId && isActiveAdminRow(other))
  ) {
    return "last_admin";
  }
  assertUniqueContact(updates.email, updates.phone, userId);
  if (updates.passwordHash !== undefined || roleChanged || deactivating) {
    row.token_version = Number(row.token_version ?? 0) + 1;
  }
  if (updates.displayName !== undefined) row.display_name = updates.displayName;
  if (updates.email !== undefined) row.email = updates.email;
  if (updates.phone !== undefined) row.phone = updates.phone;
  if (updates.passwordHash !== undefined) row.password_hash = updates.passwordHash;
  if (updates.isPhoneVerified !== undefined) {
    row.is_phone_verified = updates.isPhoneVerified;
  }
  if (updates.role !== undefined) row.role = updates.role;
  if (updates.isActive !== undefined) row.is_active = updates.isActive;
  return "updated";
}

// ============================================
// Courses
// ============================================

export function getCourses(): Course[] {
  return db.courses.map(toCourse);
}

export function getCourse(courseId: string): Course | undefined {
  const row = db.courses.find((course) => course.id === courseId);
  return row ? toCourse(row) : undefined;
}

export function getAssignmentsByCourse(courseId: string): Assignment[] {
  return db.assignments
    .filter((assignment) => assignment.course_id === courseId)
    .sort((a, b) => a.due_at.localeCompare(b.due_at))
    .map(toAssignment);
}

export function addStudentToCourse(courseId: string, studentId: string): void {
  const course = db.courses.find((entry) => entry.id === courseId);
  if (!course) return;
  const ids = parseJson<string[]>(course.student_ids, []);
  if (!ids.includes(studentId)) {
    ids.push(studentId);
    course.student_ids = JSON.stringify(ids);
  }
}

export function removeStudentFromCourse(courseId: string, studentId: string): void {
  const course = db.courses.find((entry) => entry.id === courseId);
  if (!course) return;
  course.student_ids = JSON.stringify(
    parseJson<string[]>(course.student_ids, []).filter((id) => id !== studentId),
  );
}

// ============================================
// College and departments
// ============================================

export function getColleges(): College[] {
  return db.colleges.map(toCollege);
}

export function getCollege(collegeId: string): College | undefined {
  const row = db.colleges.find((college) => college.id === collegeId);
  return row ? toCollege(row) : undefined;
}

export function getDepartments(collegeId: string): Department[] {
  return db.departments
    .filter((department) => department.college_id === collegeId)
    .map(toDepartment);
}

export function getDepartment(departmentId: string): Department | undefined {
  const row = db.departments.find((department) => department.id === departmentId);
  return row ? toDepartment(row) : undefined;
}

export function createDepartment(input: {
  collegeId: string;
  name: string;
  code: string;
  category: DepartmentCategory;
  durationMonths: number;
}): Department {
  assertReference("colleges", input.collegeId, "departments_college_id_fkey");
  const now = nowISO();
  const row = {
    id: randomUUID(),
    college_id: input.collegeId,
    name: input.name,
    code: input.code,
    category: input.category,
    duration_months: input.durationMonths,
    created_at: now,
  };
  db.departments.push(row);
  return toDepartment(row);
}

export function updateDepartment(
  departmentId: string,
  updates: Partial<{
    name: string;
    code: string;
    category: DepartmentCategory;
    durationMonths: number;
  }>,
): Department | undefined {
  const row = db.departments.find((department) => department.id === departmentId);
  if (!row) return undefined;
  if (updates.name !== undefined) row.name = updates.name;
  if (updates.code !== undefined) row.code = updates.code;
  if (updates.category !== undefined) row.category = updates.category;
  if (updates.durationMonths !== undefined) {
    row.duration_months = updates.durationMonths;
  }
  return toDepartment(row);
}

export function deleteDepartment(departmentId: string): boolean {
  const before = db.departments.length;
  db.departments = db.departments.filter(
    (department) => department.id !== departmentId,
  );
  db.student_departments = db.student_departments.filter(
    (entry) => entry.department_id !== departmentId,
  );
  // Sections cascade, and their materials with them.
  const sectionIds = new Set(
    db.sections
      .filter((section) => section.department_id === departmentId)
      .map((section) => section.id as string),
  );
  db.sections = db.sections.filter((section) => !sectionIds.has(section.id));
  db.teaching_materials = db.teaching_materials.filter(
    (material) => !sectionIds.has(material.section_id),
  );
  return db.departments.length < before;
}

// ============================================
// Assignments and submissions
// ============================================

export function getAssignment(assignmentId: string): Assignment | undefined {
  const row = db.assignments.find((assignment) => assignment.id === assignmentId);
  return row ? toAssignment(row) : undefined;
}

export function getSubmissionsByAssignment(assignmentId: string): Submission[] {
  return db.submissions
    .filter((submission) => submission.assignment_id === assignmentId)
    .map(toSubmission);
}

export function getSubmission(submissionId: string): Submission | undefined {
  const row = db.submissions.find((submission) => submission.id === submissionId);
  return row ? toSubmission(row) : undefined;
}

export function createSubmission(input: {
  assignmentId: string;
  studentId: string;
  status: SubmissionStatus;
  submittedAt: string | null;
  attachments: Attachment[];
}): Submission {
  const id = randomUUID();
  const now = nowISO();
  const attachmentsWithIds = input.attachments.map((attachment) => ({
    ...attachment,
    id: attachment.id || randomUUID(),
  }));
  const row = {
    id,
    assignment_id: input.assignmentId,
    student_id: input.studentId,
    status: input.status,
    submitted_at: input.submittedAt,
    attachments: JSON.stringify(attachmentsWithIds),
    grade: null,
    effort_score: null,
    created_at: now,
  };
  db.submissions.push(row);
  return toSubmission(row);
}

export function updateSubmission(
  submissionId: string,
  updates: Partial<{
    status: SubmissionStatus;
    submittedAt: string | null;
    attachments: Attachment[];
    grade: number | null;
    effortScore: number | null;
  }>,
): void {
  const row = db.submissions.find((submission) => submission.id === submissionId);
  if (!row) return;
  if (updates.status !== undefined) row.status = updates.status;
  if (updates.submittedAt !== undefined) row.submitted_at = updates.submittedAt;
  if (updates.attachments !== undefined) {
    row.attachments = JSON.stringify(updates.attachments);
  }
  if (updates.grade !== undefined) row.grade = updates.grade;
  if (updates.effortScore !== undefined) row.effort_score = updates.effortScore;
}

/** Fields a teacher or admin sets on an assignment. */
export interface AssignmentInput {
  title: string;
  brief: string;
  dueAt: string;
  status: AssignmentStatus;
}

/**
 * Keep an assignment's deadline event in step with it: none while it is a
 * draft, otherwise exactly one `${title} due` event at `dueAt`.
 */
function syncAssignmentEvent(row: Row): void {
  const existing = db.calendar_events.find((event) => event.assignment_id === row.id);
  if (row.status === "draft") {
    if (existing) {
      db.calendar_events = db.calendar_events.filter((event) => event !== existing);
    }
    return;
  }
  if (existing) {
    existing.course_id = row.course_id;
    existing.title = `${row.title} due`;
    existing.starts_at = row.due_at;
    return;
  }
  db.calendar_events.push({
    id: randomUUID(),
    course_id: row.course_id,
    department_id: null,
    title: `${row.title} due`,
    kind: "assignment",
    starts_at: row.due_at,
    ends_at: null,
    assignment_id: row.id,
  });
}

export function createAssignment(courseId: string, input: AssignmentInput): Assignment {
  assertReference("courses", courseId, "assignments_course_id_fkey");
  const row = {
    id: randomUUID(),
    course_id: courseId,
    title: input.title,
    brief: input.brief,
    due_at: input.dueAt,
    status: input.status,
    created_at: nowISO(),
  };
  db.assignments.push(row);
  syncAssignmentEvent(row);
  return toAssignment(row);
}

export function updateAssignment(
  assignmentId: string,
  updates: Partial<AssignmentInput>,
): Assignment | undefined {
  const row = db.assignments.find((assignment) => assignment.id === assignmentId);
  if (!row) return undefined;
  if (updates.title !== undefined) row.title = updates.title;
  if (updates.brief !== undefined) row.brief = updates.brief;
  if (updates.dueAt !== undefined) row.due_at = updates.dueAt;
  if (updates.status !== undefined) row.status = updates.status;
  syncAssignmentEvent(row);
  return toAssignment(row);
}

/**
 * Delete an assignment with its submissions, telemetry batches, effort scores,
 * integrity flags and deadline calendar event. Returns false if it doesn't exist.
 */
export function deleteAssignment(assignmentId: string): boolean {
  if (!db.assignments.some((assignment) => assignment.id === assignmentId)) return false;
  db.submissions = db.submissions.filter((entry) => entry.assignment_id !== assignmentId);
  db.telemetry_batches = db.telemetry_batches.filter(
    (batch) => batch.assignmentId !== assignmentId,
  );
  db.effort_scores = db.effort_scores.filter((score) => score.assignmentId !== assignmentId);
  db.integrity_flags = db.integrity_flags.filter(
    (entry) => entry.assignmentId !== assignmentId,
  );
  db.calendar_events = db.calendar_events.filter(
    (event) => event.assignment_id !== assignmentId,
  );
  db.assignments = db.assignments.filter((assignment) => assignment.id !== assignmentId);
  return true;
}

// ============================================
// Calendar
// ============================================

export function getCalendarEvents(
  courseIds: Set<string>,
  departmentId?: string,
): CalendarEvent[] {
  return db.calendar_events
    .filter((event) => {
      if (departmentId) {
        return (
          event.department_id === departmentId ||
          event.department_id === null ||
          event.department_id === undefined
        );
      }
      if (courseIds.size === 0) return event.course_id === null;
      return event.course_id === null || courseIds.has(event.course_id);
    })
    .map(toCalendarEvent)
    .sort((a, b) => a.startsAt.localeCompare(b.startsAt));
}

export function createCalendarEvent(input: {
  title: string;
  kind: CalendarEventKind;
  startsAt: string;
  endsAt?: string | null;
  departmentId?: string | null;
  courseId?: string | null;
}): CalendarEvent {
  assertReference("courses", input.courseId, "calendar_events_course_id_fkey");
  assertReference("departments", input.departmentId, "calendar_events_department_id_fkey");
  const row = {
    id: randomUUID(),
    course_id: input.courseId ?? null,
    department_id: input.departmentId ?? null,
    title: input.title,
    kind: input.kind,
    starts_at: input.startsAt,
    ends_at: input.endsAt ?? null,
    assignment_id: null,
  };
  db.calendar_events.push(row);
  return toCalendarEvent(row);
}

export function updateCalendarEvent(
  eventId: string,
  updates: Partial<{
    title: string;
    kind: CalendarEventKind;
    startsAt: string;
    endsAt: string | null;
    departmentId: string | null;
    courseId: string | null;
  }>,
): CalendarEvent | undefined {
  const row = db.calendar_events.find((event) => event.id === eventId);
  if (!row) return undefined;
  assertReference("courses", updates.courseId, "calendar_events_course_id_fkey");
  assertReference("departments", updates.departmentId, "calendar_events_department_id_fkey");
  if (updates.title !== undefined) row.title = updates.title;
  if (updates.kind !== undefined) row.kind = updates.kind;
  if (updates.startsAt !== undefined) row.starts_at = updates.startsAt;
  if (updates.endsAt !== undefined) row.ends_at = updates.endsAt;
  if (updates.departmentId !== undefined) row.department_id = updates.departmentId;
  if (updates.courseId !== undefined) row.course_id = updates.courseId;
  return toCalendarEvent(row);
}

export function getCalendarEvent(eventId: string): CalendarEvent | undefined {
  const row = db.calendar_events.find((event) => event.id === eventId);
  return row ? toCalendarEvent(row) : undefined;
}

export function deleteCalendarEvent(eventId: string): boolean {
  const before = db.calendar_events.length;
  db.calendar_events = db.calendar_events.filter((event) => event.id !== eventId);
  return db.calendar_events.length < before;
}

// ============================================
// Chat
// ============================================

export function getChannelsByCourse(courseId: string): ChatChannel[] {
  return db.chat_channels
    .filter((channel) => channel.course_id === courseId)
    .map(toChannel);
}

export function getChannel(channelId: string): ChatChannel | undefined {
  const row = db.chat_channels.find((channel) => channel.id === channelId);
  return row ? toChannel(row) : undefined;
}

export function getMessages(channelId: string): ChatMessage[] {
  return db.chat_messages
    .filter((message) => message.channel_id === channelId)
    .sort((a, b) => a.sent_at.localeCompare(b.sent_at))
    .map(toMessage);
}

export function createMessage(input: {
  channelId: string;
  authorId: string;
  body: string;
}): ChatMessage {
  const row = {
    id: randomUUID(),
    channel_id: input.channelId,
    author_id: input.authorId,
    body: input.body,
    sent_at: nowISO(),
  };
  db.chat_messages.push(row);
  return toMessage(row);
}

// ============================================
// Telemetry, effort and integrity
// ============================================

export function getTelemetryBatches(): SignedTelemetryBatch[] {
  return db.telemetry_batches;
}

/** One stored batch by id (replay detection), without scanning every student's. */
export function getTelemetryBatch(batchId: string): SignedTelemetryBatch | undefined {
  return db.telemetry_batches.find((batch) => batch.batchId === batchId);
}

/** The stored batches of one student + assignment, in upload order. */
export function getTelemetryBatchesFor(
  studentId: string,
  assignmentId: string,
): SignedTelemetryBatch[] {
  return db.telemetry_batches.filter(
    (batch) => batch.studentId === studentId && batch.assignmentId === assignmentId,
  );
}

export function hasTelemetryBatch(studentId: string, assignmentId: string): boolean {
  return db.telemetry_batches.some(
    (batch) => batch.studentId === studentId && batch.assignmentId === assignmentId,
  );
}

export function createTelemetryBatch(batch: SignedTelemetryBatch): void {
  db.telemetry_batches.push(batch);
}

export function getEffortScore(
  studentId: string,
  assignmentId: string,
): EffortScore | undefined {
  return db.effort_scores.find(
    (score) =>
      score.studentId === studentId && score.assignmentId === assignmentId,
  );
}

export function setEffortScore(score: EffortScore): void {
  const existing = db.effort_scores.find(
    (entry) => entry.sessionId === score.sessionId,
  );
  if (existing) {
    Object.assign(existing, score);
  } else {
    db.effort_scores.push(score);
  }
}

export function getIntegrityFlags(
  studentId: string,
  assignmentId: string,
): IntegrityFlag[] {
  const row = db.integrity_flags.find(
    (entry) =>
      entry.studentId === studentId && entry.assignmentId === assignmentId,
  );
  return row ? [...row.flags] : [];
}

export function setIntegrityFlags(
  studentId: string,
  assignmentId: string,
  flags: IntegrityFlag[],
): void {
  db.integrity_flags = db.integrity_flags.filter(
    (entry) =>
      !(entry.studentId === studentId && entry.assignmentId === assignmentId),
  );
  db.integrity_flags.push({ studentId, assignmentId, flags: [...flags] });
}

// ============================================
// SMS verification
// ============================================

/** How many codes a phone may be sent per window. */
export interface SmsSendLimit {
  /** ISO time; codes created after it count toward the limit. */
  windowStart: string;
  maxPerWindow: number;
}

/**
 * Issue a code for a phone. Only the newest code for a phone can be verified,
 * so this replaces any earlier one. Returns "rate_limited" (nothing stored)
 * when the phone already got `maxPerWindow` codes since `windowStart`; codes
 * from before the window are dropped.
 */
export function createSmsCode(
  input: {
    id: string;
    phone: string;
    code: string;
    expiresAt: string;
    createdAt?: string;
  },
  limit: SmsSendLimit,
): SmsCode | "rate_limited" {
  const sent = db.sms_verification_codes.filter(
    (entry) => entry.phone === input.phone && entry.created_at > limit.windowStart,
  );
  if (sent.length >= limit.maxPerWindow) return "rate_limited";
  db.sms_verification_codes = db.sms_verification_codes.filter(
    (entry) => entry.phone !== input.phone || entry.created_at > limit.windowStart,
  );
  db.sms_verification_codes.push({
    id: input.id,
    phone: input.phone,
    code: input.code,
    expires_at: input.expiresAt,
    attempts: 0,
    created_at: input.createdAt || nowISO(),
  });
  return input;
}

/**
 * Check `code` against the newest code sent to `phone`. A wrong guess counts
 * against it, and after `maxAttempts` wrong guesses it never matches. A match
 * consumes every code for the phone.
 */
export function verifySmsCode(phone: string, code: string, maxAttempts: number): boolean {
  const row = db.sms_verification_codes.filter((entry) => entry.phone === phone).at(-1);
  if (!row || Number(row.attempts ?? 0) >= maxAttempts) return false;
  const expiresAt = normDate(row.expires_at);
  if (!expiresAt || new Date(expiresAt).getTime() <= Date.now()) return false;
  if (row.code !== code) {
    row.attempts = Number(row.attempts ?? 0) + 1;
    return false;
  }
  db.sms_verification_codes = db.sms_verification_codes.filter((entry) => entry.phone !== phone);
  return true;
}

export function markPhoneVerified(phone: string): void {
  const row = db.users.find((user) => user.phone === phone);
  if (row) row.is_phone_verified = 1;
}

// ============================================
// Attendance
// ============================================

export function getAttendanceRecords(
  courseId?: string,
  date?: string,
): AttendanceRecord[] {
  let records = db.attendance_records;
  if (courseId) records = records.filter((row) => row.course_id === courseId);
  if (date) records = records.filter((row) => row.date === date);
  return records
    .slice()
    .sort((a, b) => b.date.localeCompare(a.date))
    .map(toAttendanceRecord);
}

export function getAttendanceRecord(id: string): AttendanceRecord | undefined {
  const row = db.attendance_records.find((record) => record.id === id);
  return row ? toAttendanceRecord(row) : undefined;
}

export function upsertAttendanceRecord(input: {
  id?: string;
  courseId: string;
  studentId: string;
  date: string;
  status: AttendanceRecord["status"];
  markedBy: string;
  notes?: string;
}): AttendanceRecord {
  assertReference("courses", input.courseId, "attendance_records_course_id_fkey");
  assertReference("users", input.studentId, "attendance_records_student_id_fkey");
  const existing = db.attendance_records.find(
    (record) =>
      record.course_id === input.courseId &&
      record.student_id === input.studentId &&
      record.date === input.date,
  );

  if (existing) {
    existing.status = input.status;
    existing.marked_by = input.markedBy;
    existing.notes = input.notes ?? "";
    return toAttendanceRecord(existing);
  }

  const row = {
    id: input.id || randomUUID(),
    course_id: input.courseId,
    student_id: input.studentId,
    date: input.date,
    status: input.status,
    marked_by: input.markedBy,
    notes: input.notes ?? "",
    created_at: nowISO(),
  };
  db.attendance_records.push(row);
  return toAttendanceRecord(row);
}

// ============================================
// Teacher notes
// ============================================

export function getTeacherNotes(
  courseId?: string,
  courseCode?: string,
): TeacherNote[] {
  let notes = db.teacher_notes;
  if (courseId) notes = notes.filter((note) => note.course_id === courseId);
  if (courseCode) {
    notes = notes.filter((note) => note.course_code === courseCode);
  }
  return notes
    .slice()
    .sort((a, b) => b.created_at.localeCompare(a.created_at))
    .map(toTeacherNote);
}

export function getTeacherNote(id: string): TeacherNote | undefined {
  const row = db.teacher_notes.find((note) => note.id === id);
  return row ? toTeacherNote(row) : undefined;
}

export function upsertTeacherNote(input: {
  id?: string;
  courseId: string;
  bookName: string;
  courseCode: string;
  title: string;
  content: string;
  authorId: string;
}): TeacherNote {
  assertReference("courses", input.courseId, "teacher_notes_course_id_fkey");
  assertReference("users", input.authorId, "teacher_notes_author_id_fkey");
  const now = nowISO();
  const existing = db.teacher_notes.find((note) => note.id === input.id);
  if (existing) {
    existing.book_name = input.bookName;
    existing.course_code = input.courseCode;
    existing.title = input.title;
    existing.content = input.content;
    existing.updated_at = now;
    return toTeacherNote(existing);
  }

  const row = {
    id: input.id || randomUUID(),
    course_id: input.courseId,
    book_name: input.bookName,
    course_code: input.courseCode,
    title: input.title,
    content: input.content,
    author_id: input.authorId,
    created_at: now,
    updated_at: now,
  };
  db.teacher_notes.push(row);
  return toTeacherNote(row);
}

export function deleteTeacherNote(id: string): void {
  db.teacher_notes = db.teacher_notes.filter((note) => note.id !== id);
}

// ============================================
// Student departments
// ============================================

export function getStudentDepartments(
  studentId?: string,
  departmentId?: string,
): StudentDepartment[] {
  let entries = db.student_departments;
  if (studentId) {
    entries = entries.filter((entry) => entry.student_id === studentId);
  }
  if (departmentId) {
    entries = entries.filter((entry) => entry.department_id === departmentId);
  }
  return entries
    .slice()
    .sort((a, b) => b.enrolled_at.localeCompare(a.enrolled_at))
    .map(toStudentDepartment);
}

export function enrollStudentInDepartment(input: {
  studentId: string;
  departmentId: string;
  enrolledBy: string;
}): StudentDepartment {
  assertReference("users", input.studentId, "student_departments_student_id_fkey");
  assertReference("departments", input.departmentId, "student_departments_department_id_fkey");
  const existing = db.student_departments.find(
    (entry) =>
      entry.student_id === input.studentId &&
      entry.department_id === input.departmentId,
  );
  if (existing) return toStudentDepartment(existing);

  const row = {
    id: randomUUID(),
    student_id: input.studentId,
    department_id: input.departmentId,
    enrolled_at: nowISO(),
    enrolled_by: input.enrolledBy,
    year: null,
    section_id: null,
  };
  db.student_departments.push(row);
  return toStudentDepartment(row);
}

export function unenrollStudentFromDepartment(
  studentId: string,
  departmentId: string,
): void {
  db.student_departments = db.student_departments.filter(
    (entry) =>
      !(
        entry.student_id === studentId &&
        entry.department_id === departmentId
      ),
  );
}

export function getStudentsByDepartment(departmentId: string): User[] {
  const studentIds = new Set(
    db.student_departments
      .filter((entry) => entry.department_id === departmentId)
      .map((entry) => entry.student_id),
  );
  return db.users
    .filter((user) => user.role === "student" && studentIds.has(user.id))
    .map(toUser);
}

export function getDepartmentsByStudent(studentId: string): Department[] {
  const departmentIds = new Set(
    db.student_departments
      .filter((entry) => entry.student_id === studentId)
      .map((entry) => entry.department_id),
  );
  return db.departments
    .filter((department) => departmentIds.has(department.id))
    .map(toDepartment);
}

export function getStudentsByCourse(courseId: string): User[] {
  const course = db.courses.find((entry) => entry.id === courseId);
  if (!course) return [];
  const studentIds = new Set(parseJson<string[]>(course.student_ids, []));
  return db.users
    .filter((user) => user.role === "student" && studentIds.has(user.id))
    .map(toUser);
}

// ============================================
// Sections and placements
// ============================================

export interface SectionFilter {
  departmentId?: string;
  /** Only sections this teacher is assigned to. */
  teacherId?: string;
  /** Only sections this student is placed in. */
  studentId?: string;
}

const isStudentRow = (studentId: string) =>
  db.users.some((user) => user.id === studentId && user.role === "student");

function sectionRow(row: Row): Row {
  const department = db.departments.find((entry) => entry.id === row.department_id);
  return {
    ...row,
    department_name: department?.name ?? "",
    department_code: department?.code ?? "",
    student_count: db.student_departments.filter(
      (entry) => entry.section_id === row.id && isStudentRow(entry.student_id),
    ).length,
  };
}

/** Sections in creation order; the routes sort them for display. */
export function getSections(filter: SectionFilter = {}): Section[] {
  return db.sections
    .filter((row) => !filter.departmentId || row.department_id === filter.departmentId)
    .filter(
      (row) =>
        !filter.teacherId ||
        parseJson<string[]>(row.teacher_ids, []).includes(filter.teacherId),
    )
    .filter(
      (row) =>
        !filter.studentId ||
        db.student_departments.some(
          (entry) => entry.section_id === row.id && entry.student_id === filter.studentId,
        ),
    )
    .map((row) => toSection(sectionRow(row)));
}

export function getSection(sectionId: string): Section | undefined {
  const row = db.sections.find((section) => section.id === sectionId);
  return row ? toSection(sectionRow(row)) : undefined;
}

/** Like the UNIQUE (department_id, year, name) constraint on sections. */
function assertUniqueSection(departmentId: string, year: number, name: string, sectionId: string) {
  if (
    db.sections.some(
      (row) =>
        row.id !== sectionId &&
        row.department_id === departmentId &&
        row.year === year &&
        row.name === name,
    )
  ) {
    throw constraintError(
      "23505",
      'duplicate key value violates unique constraint "sections_department_id_year_name_key"',
    );
  }
}

export function createSection(input: {
  departmentId: string;
  year: number;
  name: string;
  teacherIds: string[];
}): Section {
  assertReference("departments", input.departmentId, "sections_department_id_fkey");
  const row = {
    id: randomUUID(),
    department_id: input.departmentId,
    year: input.year,
    name: input.name,
    teacher_ids: JSON.stringify([...new Set(input.teacherIds)]),
    created_at: nowISO(),
  };
  assertUniqueSection(row.department_id, row.year, row.name, row.id);
  db.sections.push(row);
  return toSection(sectionRow(row));
}

/** Update a section. A new year moves its students to that year too. */
export function updateSection(
  sectionId: string,
  updates: Partial<{ name: string; year: number; teacherIds: string[] }>,
): Section | undefined {
  const row = db.sections.find((section) => section.id === sectionId);
  if (!row) return undefined;
  const name = updates.name ?? row.name;
  const year = updates.year ?? row.year;
  assertUniqueSection(row.department_id, year, name, row.id);
  row.name = name;
  if (updates.teacherIds !== undefined) {
    row.teacher_ids = JSON.stringify([...new Set(updates.teacherIds)]);
  }
  if (year !== row.year) {
    row.year = year;
    for (const entry of db.student_departments) {
      if (entry.section_id === sectionId) entry.year = year;
    }
  }
  return toSection(sectionRow(row));
}

/** Delete a section: its students stay in their department and year, unassigned; its materials go. */
export function deleteSection(sectionId: string): boolean {
  if (!db.sections.some((section) => section.id === sectionId)) return false;
  for (const entry of db.student_departments) {
    if (entry.section_id === sectionId) entry.section_id = null;
  }
  db.teaching_materials = db.teaching_materials.filter(
    (material) => material.section_id !== sectionId,
  );
  db.sections = db.sections.filter((section) => section.id !== sectionId);
  return true;
}

export interface PlacementFilter {
  departmentId?: string;
  sectionId?: string;
  studentId?: string;
}

/** Students' department placements (students only), in enrollment order; routes sort. */
export function getPlacements(filter: PlacementFilter = {}): SectionStudent[] {
  const rows: Row[] = [];
  for (const entry of db.student_departments) {
    if (filter.departmentId && entry.department_id !== filter.departmentId) continue;
    if (filter.sectionId && entry.section_id !== filter.sectionId) continue;
    if (filter.studentId && entry.student_id !== filter.studentId) continue;
    const user = db.users.find((row) => row.id === entry.student_id);
    if (!user || user.role !== "student") continue;
    rows.push({ ...entry, display_name: user.display_name, email: user.email, phone: user.phone });
  }
  return rows.map(toSectionStudent);
}

/**
 * Set a student's placement in a department (created if missing). A different
 * `fromDepartmentId` removes the student from that department (a move). The
 * caller validates the year and section.
 */
export function setStudentPlacement(input: {
  studentId: string;
  departmentId: string;
  fromDepartmentId?: string | null;
  year: number | null;
  sectionId: string | null;
  placedBy: string;
}): SectionStudent | undefined {
  assertReference("users", input.studentId, "student_departments_student_id_fkey");
  assertReference("departments", input.departmentId, "student_departments_department_id_fkey");
  assertReference("sections", input.sectionId, "student_departments_section_id_fkey");
  if (input.fromDepartmentId && input.fromDepartmentId !== input.departmentId) {
    unenrollStudentFromDepartment(input.studentId, input.fromDepartmentId);
  }
  let row = db.student_departments.find(
    (entry) => entry.student_id === input.studentId && entry.department_id === input.departmentId,
  );
  if (!row) {
    row = {
      id: randomUUID(),
      student_id: input.studentId,
      department_id: input.departmentId,
      enrolled_at: nowISO(),
      enrolled_by: input.placedBy,
    };
    db.student_departments.push(row);
  }
  row.year = input.year;
  row.section_id = input.sectionId;
  return getPlacements({ studentId: input.studentId, departmentId: input.departmentId })[0];
}

// ============================================
// Teaching materials
// ============================================

export interface MaterialFilter {
  courseId?: string;
  sectionId?: string;
}

function materialRow(row: Row): Row {
  const uploader = db.users.find((user) => user.id === row.uploaded_by);
  return { ...row, uploaded_by_name: uploader?.display_name ?? "" };
}

/** Materials newest first (ties: latest added first). */
export function getMaterials(filter: MaterialFilter = {}): TeachingMaterial[] {
  return db.teaching_materials
    .map((row, index) => ({ row, index }))
    .filter(({ row }) => !filter.courseId || row.course_id === filter.courseId)
    .filter(({ row }) => !filter.sectionId || row.section_id === filter.sectionId)
    .sort((a, b) => b.row.created_at.localeCompare(a.row.created_at) || b.index - a.index)
    .map(({ row }) => toMaterial(materialRow(row)));
}

export function getMaterial(materialId: string): TeachingMaterial | undefined {
  const row = db.teaching_materials.find((material) => material.id === materialId);
  return row ? toMaterial(materialRow(row)) : undefined;
}

export function createMaterial(input: {
  title: string;
  description: string;
  kind: MaterialKind;
  source: MaterialSource;
  url: string;
  fileName: string | null;
  contentType: string | null;
  sizeBytes: number | null;
  courseId: string | null;
  sectionId: string | null;
  uploadedBy: string;
}): TeachingMaterial {
  assertReference("courses", input.courseId, "teaching_materials_course_id_fkey");
  assertReference("sections", input.sectionId, "teaching_materials_section_id_fkey");
  assertReference("users", input.uploadedBy, "teaching_materials_uploaded_by_fkey");
  const row = {
    id: randomUUID(),
    title: input.title,
    description: input.description,
    kind: input.kind,
    source: input.source,
    url: input.url,
    file_name: input.fileName,
    content_type: input.contentType,
    size_bytes: input.sizeBytes,
    course_id: input.courseId,
    section_id: input.sectionId,
    uploaded_by: input.uploadedBy,
    created_at: nowISO(),
  };
  db.teaching_materials.push(row);
  return toMaterial(materialRow(row));
}

export function updateMaterial(
  materialId: string,
  updates: Partial<{ title: string; description: string }>,
): TeachingMaterial | undefined {
  const row = db.teaching_materials.find((material) => material.id === materialId);
  if (!row) return undefined;
  if (updates.title !== undefined) row.title = updates.title;
  if (updates.description !== undefined) row.description = updates.description;
  return toMaterial(materialRow(row));
}

export function deleteMaterial(materialId: string): boolean {
  const before = db.teaching_materials.length;
  db.teaching_materials = db.teaching_materials.filter((material) => material.id !== materialId);
  return db.teaching_materials.length < before;
}

// ============================================
// Admin console
// ============================================
//
// These mirror pg-store.ts, including what Postgres does through foreign keys
// (ON DELETE CASCADE, or refusing to delete a referenced row).

/** `id` added to (or removed from) a JSON id list, as the stored JSON string. */
function withId(ids: unknown, id: string): string {
  const list = parseJson<string[]>(ids, []);
  return JSON.stringify(list.includes(id) ? list : [...list, id]);
}

function withoutId(ids: unknown, id: string): string {
  return JSON.stringify(parseJson<string[]>(ids, []).filter((entry) => entry !== id));
}

export type DeleteUserResult = "deleted" | "not_found" | "in_use" | "last_admin";

/**
 * Delete a user and everything that belongs only to them: roster and channel
 * membership, chat messages, submissions, attendance, telemetry, effort scores,
 * integrity flags, department enrollments and section assignments. The only
 * active admin is "last_admin", and a user who still teaches a course, authored
 * course notes or uploaded teaching materials is "in_use"; in both cases
 * nothing is deleted.
 */
export function deleteUser(userId: string): DeleteUserResult {
  const user = db.users.find((row) => row.id === userId);
  if (!user) return "not_found";
  if (
    isActiveAdminRow(user) &&
    !db.users.some((other) => other.id !== userId && isActiveAdminRow(other))
  ) {
    return "last_admin";
  }
  // courses.teacher_id, teacher_notes.author_id and teaching_materials.uploaded_by
  // have no ON DELETE action.
  if (
    db.courses.some((course) => course.teacher_id === userId) ||
    db.teacher_notes.some((note) => note.author_id === userId) ||
    db.teaching_materials.some((material) => material.uploaded_by === userId)
  ) {
    return "in_use";
  }

  for (const section of db.sections) {
    if (parseJson<string[]>(section.teacher_ids, []).includes(userId)) {
      section.teacher_ids = withoutId(section.teacher_ids, userId);
    }
  }

  for (const course of db.courses) {
    if (parseJson<string[]>(course.student_ids, []).includes(userId)) {
      course.student_ids = withoutId(course.student_ids, userId);
    }
  }
  for (const channel of db.chat_channels) {
    if (parseJson<string[]>(channel.member_ids, []).includes(userId)) {
      channel.member_ids = withoutId(channel.member_ids, userId);
    }
  }
  db.chat_messages = db.chat_messages.filter((message) => message.author_id !== userId);
  db.submissions = db.submissions.filter((submission) => submission.student_id !== userId);
  db.attendance_records = db.attendance_records.filter((record) => record.student_id !== userId);
  db.telemetry_batches = db.telemetry_batches.filter((batch) => batch.studentId !== userId);
  db.effort_scores = db.effort_scores.filter((score) => score.studentId !== userId);
  db.integrity_flags = db.integrity_flags.filter((entry) => entry.studentId !== userId);
  db.student_departments = db.student_departments.filter(
    (entry) => entry.student_id !== userId,
  );
  if (user.phone) {
    db.sms_verification_codes = db.sms_verification_codes.filter(
      (code) => code.phone !== user.phone,
    );
  }
  db.users = db.users.filter((row) => row.id !== userId);
  return "deleted";
}

/** Create a course; it is added to the teacher's courseIds (taught courses). */
export function createCourse(input: {
  title: string;
  code: string;
  term: string;
  teacherId: string;
}): Course {
  const row = {
    id: randomUUID(),
    title: input.title,
    code: input.code,
    teacher_id: input.teacherId,
    student_ids: "[]",
    term: input.term,
    created_at: nowISO(),
  };
  db.courses.push(row);
  const teacher = db.users.find((user) => user.id === input.teacherId);
  if (teacher) teacher.course_ids = withId(teacher.course_ids, row.id);
  return toCourse(row);
}

/**
 * Update a course. A new teacher takes the previous one's place in the
 * course's chat channels and in the teachers' courseIds.
 */
export function updateCourse(
  courseId: string,
  updates: Partial<{ title: string; code: string; term: string; teacherId: string }>,
): Course | undefined {
  const row = db.courses.find((course) => course.id === courseId);
  if (!row) return undefined;
  if (updates.title !== undefined) row.title = updates.title;
  if (updates.code !== undefined) row.code = updates.code;
  if (updates.term !== undefined) row.term = updates.term;
  const previous: string = row.teacher_id;
  const next = updates.teacherId;
  if (next !== undefined && next !== previous) {
    row.teacher_id = next;
    for (const user of db.users) {
      if (user.id === previous) user.course_ids = withoutId(user.course_ids, courseId);
      if (user.id === next) user.course_ids = withId(user.course_ids, courseId);
    }
    for (const channel of db.chat_channels) {
      if (channel.course_id !== courseId) continue;
      channel.member_ids = withId(withoutId(channel.member_ids, previous), next);
    }
  }
  return toCourse(row);
}

/**
 * Delete a course with its assignments (and their submissions, telemetry,
 * effort scores and integrity flags), chat channels and messages, course
 * calendar events, attendance and notes. Returns false if it doesn't exist.
 */
export function deleteCourse(courseId: string): boolean {
  if (!db.courses.some((course) => course.id === courseId)) return false;
  const assignmentIds = new Set(
    db.assignments
      .filter((assignment) => assignment.course_id === courseId)
      .map((assignment) => assignment.id as string),
  );
  const channelIds = new Set(
    db.chat_channels
      .filter((channel) => channel.course_id === courseId)
      .map((channel) => channel.id as string),
  );

  db.submissions = db.submissions.filter(
    (submission) => !assignmentIds.has(submission.assignment_id),
  );
  db.telemetry_batches = db.telemetry_batches.filter(
    (batch) => !assignmentIds.has(batch.assignmentId),
  );
  db.effort_scores = db.effort_scores.filter((score) => !assignmentIds.has(score.assignmentId));
  db.integrity_flags = db.integrity_flags.filter(
    (entry) => !assignmentIds.has(entry.assignmentId),
  );
  db.assignments = db.assignments.filter((assignment) => assignment.course_id !== courseId);
  db.chat_messages = db.chat_messages.filter((message) => !channelIds.has(message.channel_id));
  db.chat_channels = db.chat_channels.filter((channel) => channel.course_id !== courseId);
  db.calendar_events = db.calendar_events.filter((event) => event.course_id !== courseId);
  db.attendance_records = db.attendance_records.filter(
    (record) => record.course_id !== courseId,
  );
  db.teacher_notes = db.teacher_notes.filter((note) => note.course_id !== courseId);
  db.teaching_materials = db.teaching_materials.filter(
    (material) => material.course_id !== courseId,
  );
  for (const user of db.users) {
    if (parseJson<string[]>(user.course_ids, []).includes(courseId)) {
      user.course_ids = withoutId(user.course_ids, courseId);
    }
  }
  db.courses = db.courses.filter((course) => course.id !== courseId);
  return true;
}

/**
 * Replace a course roster. Students' courseIds follow the roster (added and
 * removed), and the course's chat channels gain the added students and lose
 * the removed ones. The caller checks that every id is a student.
 */
export function setCourseStudents(courseId: string, studentIds: string[]): Course | undefined {
  const row = db.courses.find((course) => course.id === courseId);
  if (!row) return undefined;
  const previous = parseJson<string[]>(row.student_ids, []);
  const next = [...new Set(studentIds)];
  const roster = new Set(next);
  const added = next.filter((id) => !previous.includes(id));
  const removed = previous.filter((id) => !roster.has(id));

  row.student_ids = JSON.stringify(next);
  for (const user of db.users) {
    if (roster.has(user.id)) {
      user.course_ids = withId(user.course_ids, courseId);
    } else if (
      user.role === "student" &&
      parseJson<string[]>(user.course_ids, []).includes(courseId)
    ) {
      user.course_ids = withoutId(user.course_ids, courseId);
    }
  }
  for (const channel of db.chat_channels) {
    if (channel.course_id !== courseId) continue;
    let members = channel.member_ids;
    for (const id of removed) members = withoutId(members, id);
    for (const id of added) members = withId(members, id);
    channel.member_ids = members;
  }
  return toCourse(row);
}

/**
 * Effort score and integrity flags per student + assignment. Like
 * getEffortScore, the first recorded session is the pair's score.
 */
export function getIntegrityRows(): IntegrityRow[] {
  const seen = new Set<string>();
  const rows: IntegrityRow[] = [];
  for (const score of db.effort_scores) {
    const key = `${score.studentId}\u0000${score.assignmentId}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const student = db.users.find((user) => user.id === score.studentId);
    const assignment = db.assignments.find((entry) => entry.id === score.assignmentId);
    const course = assignment && db.courses.find((entry) => entry.id === assignment.course_id);
    if (!student || !assignment || !course) continue;
    rows.push({
      studentId: score.studentId,
      studentName: student.display_name,
      assignmentId: score.assignmentId,
      assignmentTitle: assignment.title,
      courseId: course.id,
      courseTitle: course.title,
      score: score.score,
      flags: getIntegrityFlags(score.studentId, score.assignmentId),
      computedAt: score.computedAt,
    });
  }
  return rows;
}

/** Overview counts that are plain row counts (flagged reports come from getIntegrityRows). */
export type EntityCounts = Omit<Overview["counts"], "flaggedReports">;

export function getEntityCounts(): EntityCounts {
  const users = db.users.map(toUser);
  const byRole = (role: Role) => users.filter((user) => user.role === role).length;
  return {
    students: byRole("student"),
    teachers: byRole("teacher"),
    admins: byRole("admin"),
    inactiveUsers: users.filter((user) => user.isActive === false).length,
    courses: db.courses.length,
    departments: db.departments.length,
    assignments: db.assignments.length,
    submissions: db.submissions.length,
    telemetryBatches: db.telemetry_batches.length,
  };
}

/** Highest applied schema migration, or null if none is recorded. */
export function getSchemaVersion(): number | null {
  const versions = db.schema_version.map((row) => Number(row.version));
  return versions.length > 0 ? Math.max(...versions) : null;
}
