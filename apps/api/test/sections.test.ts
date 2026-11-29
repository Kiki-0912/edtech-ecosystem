// Sections, teacher assignment and student placement on the seeded in-memory store.
// Tests share one app and run in order; each leaves the seed usable for the next.
import { after, before, describe, test } from "node:test";
import assert from "node:assert/strict";
import type { FastifyInstance, LightMyRequestResponse } from "fastify";
import type { DepartmentStructure, Section, SectionStudent } from "@edtech/shared";
import { buildApp } from "../src/create-app";

const PASSWORD = "password123";
const ADMIN = "+15550001005"; // u-admin-1
const TEACHER = "+15550001001"; // u-teacher-1, assigned to sec-cit-1-a
const STUDENT_1 = "+15550001002"; // u-student-1, CIT year 1 section A
const STUDENT_2 = "+15550001003"; // u-student-2, EEE, not placed

type Method = "GET" | "POST" | "PATCH" | "PUT" | "DELETE";
type Headers = { authorization: string };

let app: FastifyInstance;
const as: Record<string, Headers> = {};
let otherTeacherId: string;

async function signIn(phone: string, password = PASSWORD): Promise<Headers> {
  const res = await app.inject({
    method: "POST",
    url: "/api/v1/auth/login",
    payload: { phone, password },
  });
  assert.equal(res.statusCode, 200, res.body);
  return { authorization: `Bearer ${res.json().data.token}` };
}

const call = (who: Headers, method: Method, path: string, payload?: object) =>
  app.inject({ method, url: `/api/v1${path}`, headers: who, payload });

function expectError(res: LightMyRequestResponse, status: number, code: string) {
  assert.equal(res.statusCode, status, res.body);
  assert.equal(res.json().error.code, code, res.body);
}

async function structure(departmentId = "dept-cit"): Promise<DepartmentStructure> {
  const res = await call(as.admin, "GET", `/departments/${departmentId}/structure`);
  assert.equal(res.statusCode, 200, res.body);
  return res.json().data;
}

const placementOf = (s: DepartmentStructure, studentId: string) =>
  s.students.find((student) => student.id === studentId);

before(async () => {
  app = await buildApp();
  as.admin = await signIn(ADMIN);
  as.teacher = await signIn(TEACHER);
  as.student1 = await signIn(STUDENT_1);
  as.student2 = await signIn(STUDENT_2);
  const created = await app.inject({
    method: "POST",
    url: "/api/v1/admin/users",
    headers: as.admin,
    payload: {
      displayName: "Second Teacher",
      phone: "+15558880001",
      role: "teacher",
      password: "teacher-pass-1",
    },
  });
  assert.equal(created.statusCode, 201, created.body);
  otherTeacherId = created.json().data.id;
  as.otherTeacher = await signIn("+15558880001", "teacher-pass-1");
});

after(async () => {
  await app?.close();
});

describe("department structure", () => {
  test("has the seeded sections, years and placements in display order", async () => {
    const s = await structure();
    assert.equal(s.department.id, "dept-cit");
    assert.equal(s.years, 3);
    assert.deepEqual(
      s.sections.map((section) => [section.id, section.year, section.name]),
      [
        ["sec-cit-1-a", 1, "A"],
        ["sec-cit-1-b", 1, "B"],
      ],
    );
    const a = s.sections[0]!;
    assert.deepEqual(Object.keys(a).sort(), [
      "createdAt",
      "departmentCode",
      "departmentId",
      "departmentName",
      "id",
      "name",
      "studentCount",
      "teacherIds",
      "year",
    ]);
    assert.equal(a.departmentCode, "CIT");
    assert.equal(a.departmentName, "Computer Info Tech.");
    assert.deepEqual(a.teacherIds, ["u-teacher-1"]);
    assert.equal(a.studentCount, 2);

    // A-Z by display name: Aeliya, Saifi.
    assert.deepEqual(
      s.students.map((student) => student.id),
      ["u-student-1", "u-student-3"],
    );
    assert.deepEqual(s.students[0], {
      id: "u-student-1",
      displayName: "Aeliya",
      email: "aeliya@example.edu",
      phone: "+15550001002",
      departmentId: "dept-cit",
      year: 1,
      sectionId: "sec-cit-1-a",
    } satisfies SectionStudent);
  });

  test("years follow the department duration (6 months = 1, 24 months = 2)", async () => {
    assert.equal((await structure("dept-cnc")).years, 1);
    assert.equal((await structure("dept-adm")).years, 2);
  });

  test("teachers can read it, students cannot, unknown departments are 404", async () => {
    const res = await call(as.otherTeacher, "GET", "/departments/dept-cit/structure");
    assert.equal(res.statusCode, 200, res.body);
    expectError(await call(as.student1, "GET", "/departments/dept-cit/structure"), 403, "FORBIDDEN");
    expectError(await call(as.admin, "GET", "/departments/nope/structure"), 404, "NOT_FOUND");
    const anonymous = await app.inject({ method: "GET", url: "/api/v1/departments/dept-cit/structure" });
    assert.equal(anonymous.statusCode, 401);
  });

  test("sections sort naturally by year then name", async () => {
    for (const [year, name] of [
      [2, "b"],
      [2, "A10"],
      [2, "A2"],
    ] as const) {
      const res = await call(as.admin, "POST", "/departments/dept-civ/sections", { year, name });
      assert.equal(res.statusCode, 201, res.body);
    }
    await call(as.admin, "POST", "/departments/dept-civ/sections", { year: 1, name: "Z" });
    const s = await structure("dept-civ");
    assert.deepEqual(
      s.sections.map((section) => `${section.year}${section.name}`),
      ["1Z", "2A2", "2A10", "2b"],
    );
  });
});

describe("creating and editing sections", () => {
  test("only admins create sections", async () => {
    for (const who of [as.teacher, as.student1]) {
      expectError(
        await call(who, "POST", "/departments/dept-cit/sections", { year: 1, name: "C" }),
        403,
        "FORBIDDEN",
      );
    }
  });

  test("validates year, name, teachers and body types", async () => {
    const post = (payload: object, dept = "dept-cit") =>
      call(as.admin, "POST", `/departments/${dept}/sections`, payload);
    expectError(await post({ year: 0, name: "C" }), 400, "VALIDATION_ERROR");
    expectError(await post({ year: 4, name: "C" }), 400, "VALIDATION_ERROR");
    expectError(await post({ year: 2, name: "C" }, "dept-cnc"), 400, "VALIDATION_ERROR");
    expectError(await post({ year: 1, name: "   " }), 400, "VALIDATION_ERROR");
    expectError(await post({ year: 1, name: "x".repeat(41) }), 400, "VALIDATION_ERROR");
    expectError(await post({ year: "1", name: "C" }), 400, "INVALID_BODY");
    expectError(await post({ name: "C" }), 400, "INVALID_BODY");
    expectError(
      await post({ year: 1, name: "C", teacherIds: ["u-student-1"] }),
      400,
      "INVALID_TEACHER",
    );
    expectError(await post({ year: 1, name: "C", teacherIds: ["nobody"] }), 400, "INVALID_TEACHER");
    expectError(await post({ year: 1, name: "C" }, "no-such-dept"), 404, "NOT_FOUND");
  });

  test("a duplicate name in the same department and year is 409 (case-insensitive)", async () => {
    const dup = await call(as.admin, "POST", "/departments/dept-cit/sections", {
      year: 1,
      name: " a ",
    });
    expectError(dup, 409, "SECTION_EXISTS");
    // Same name in another year is fine.
    const other = await call(as.admin, "POST", "/departments/dept-cit/sections", {
      year: 2,
      name: "A",
    });
    assert.equal(other.statusCode, 201, other.body);
    assert.equal(other.json().data.studentCount, 0);
  });

  test("creates with trimmed name and teachers; PATCH renames, reassigns and moves year", async () => {
    const created = await call(as.admin, "POST", "/departments/dept-cit/sections", {
      year: 1,
      name: "  C  ",
      teacherIds: [otherTeacherId],
    });
    assert.equal(created.statusCode, 201, created.body);
    const section: Section = created.json().data;
    assert.equal(section.name, "C");
    assert.deepEqual(section.teacherIds, [otherTeacherId]);
    assert.equal(section.departmentCode, "CIT");

    // Place a student in it, then move the section to year 3: the student follows.
    const placed = await call(as.admin, "PUT", "/students/u-student-4/placement", {
      departmentId: "dept-cit",
      sectionId: section.id,
    });
    assert.equal(placed.statusCode, 200, placed.body);
    assert.equal(placed.json().data.year, 1);

    const patched = await call(as.admin, "PATCH", `/sections/${section.id}`, {
      name: "Evening",
      year: 3,
      teacherIds: [otherTeacherId, "u-teacher-1"],
    });
    assert.equal(patched.statusCode, 200, patched.body);
    assert.equal(patched.json().data.name, "Evening");
    assert.equal(patched.json().data.year, 3);
    assert.equal(patched.json().data.studentCount, 1);
    assert.deepEqual(patched.json().data.teacherIds, [otherTeacherId, "u-teacher-1"]);
    assert.deepEqual(placementOf(await structure(), "u-student-4"), {
      id: "u-student-4",
      displayName: "Shakeel",
      email: "shakeel@example.edu",
      phone: "+15550001006",
      departmentId: "dept-cit",
      year: 3,
      sectionId: section.id,
    });

    expectError(await call(as.admin, "PATCH", `/sections/${section.id}`, { year: 9 }), 400, "VALIDATION_ERROR");
    expectError(await call(as.admin, "PATCH", `/sections/${section.id}`, { name: "" }), 400, "VALIDATION_ERROR");
    expectError(
      await call(as.admin, "PATCH", `/sections/${section.id}`, { teacherIds: ["u-admin-1"] }),
      400,
      "INVALID_TEACHER",
    );
    // Moving it into year 2 where "A" exists, renamed to "a", clashes.
    expectError(
      await call(as.admin, "PATCH", `/sections/${section.id}`, { year: 2, name: "a" }),
      409,
      "SECTION_EXISTS",
    );
    expectError(await call(as.teacher, "PATCH", `/sections/${section.id}`, { name: "X" }), 403, "FORBIDDEN");
    expectError(await call(as.admin, "PATCH", "/sections/nope", { name: "X" }), 404, "NOT_FOUND");
  });
});

describe("listing sections and their students", () => {
  test("GET /sections is scoped by role", async () => {
    const all: Section[] = (await call(as.admin, "GET", "/sections")).json().data;
    assert.ok(all.length >= 6);
    // Sorted by department code, year, name.
    const keys = all.map((s) => `${s.departmentCode}|${s.year}|${s.name}`);
    assert.equal(keys[0], "CIT|1|A");
    assert.ok(keys.indexOf("CIT|1|B") < keys.indexOf("CIT|2|A"));
    assert.ok(keys.indexOf("CIT|3|Evening") < keys.indexOf("CIV|1|Z"));

    const mine: Section[] = (await call(as.teacher, "GET", "/sections")).json().data;
    assert.deepEqual(
      mine.map((s) => s.name),
      ["A", "Evening"],
    );
    const other: Section[] = (await call(as.otherTeacher, "GET", "/sections")).json().data;
    assert.deepEqual(
      other.map((s) => s.name),
      ["Evening"],
    );
    const student: Section[] = (await call(as.student1, "GET", "/sections")).json().data;
    assert.deepEqual(
      student.map((s) => s.id),
      ["sec-cit-1-a"],
    );
    assert.deepEqual((await call(as.student2, "GET", "/sections")).json().data, []);
  });

  test("section students: admin or an assigned teacher; A-Z", async () => {
    const res = await call(as.teacher, "GET", "/sections/sec-cit-1-a/students");
    assert.equal(res.statusCode, 200, res.body);
    assert.deepEqual(
      res.json().data.map((s: SectionStudent) => s.displayName),
      ["Aeliya", "Saifi"],
    );
    const admin = await call(as.admin, "GET", "/sections/sec-cit-1-b/students");
    assert.deepEqual(admin.json().data, []);
    expectError(await call(as.otherTeacher, "GET", "/sections/sec-cit-1-a/students"), 403, "FORBIDDEN");
    expectError(await call(as.student1, "GET", "/sections/sec-cit-1-a/students"), 403, "FORBIDDEN");
    expectError(await call(as.admin, "GET", "/sections/nope/students"), 404, "NOT_FOUND");
  });
});

describe("student placement", () => {
  const place = (studentId: string, payload: object, who = as.admin) =>
    call(who, "PUT", `/students/${studentId}/placement`, payload);

  test("moves a student between sections (idempotent) and to another year's unassigned", async () => {
    for (let i = 0; i < 2; i++) {
      const res = await place("u-student-1", { departmentId: "dept-cit", sectionId: "sec-cit-1-b" });
      assert.equal(res.statusCode, 200, res.body);
      assert.deepEqual(res.json().data, {
        id: "u-student-1",
        displayName: "Aeliya",
        email: "aeliya@example.edu",
        phone: "+15550001002",
        departmentId: "dept-cit",
        year: 1,
        sectionId: "sec-cit-1-b",
      });
    }
    let s = await structure();
    assert.equal(s.sections.find((x) => x.id === "sec-cit-1-a")!.studentCount, 1);
    assert.equal(s.sections.find((x) => x.id === "sec-cit-1-b")!.studentCount, 1);
    assert.equal(s.students.filter((x) => x.id === "u-student-1").length, 1);

    const unassigned = await place("u-student-1", { departmentId: "dept-cit", year: 2, sectionId: null });
    assert.equal(unassigned.statusCode, 200, unassigned.body);
    assert.equal(unassigned.json().data.year, 2);
    assert.equal(unassigned.json().data.sectionId, null);

    // A section forces its year, whatever year was sent.
    const forced = await place("u-student-1", {
      departmentId: "dept-cit",
      year: 3,
      sectionId: "sec-cit-1-a",
    });
    assert.equal(forced.json().data.year, 1);

    // No year and no section: placed in the department only.
    const bare = await place("u-student-1", { departmentId: "dept-cit" });
    assert.equal(bare.json().data.year, null);
    assert.equal(bare.json().data.sectionId, null);
    s = await structure();
    assert.equal(placementOf(s, "u-student-1")?.year, null);

    await place("u-student-1", { departmentId: "dept-cit", sectionId: "sec-cit-1-a" });
  });

  test("moves a student to another department with fromDepartmentId", async () => {
    const res = await place("u-student-2", {
      departmentId: "dept-cit",
      fromDepartmentId: "dept-eee",
      year: 1,
    });
    assert.equal(res.statusCode, 200, res.body);
    assert.equal(res.json().data.departmentId, "dept-cit");
    assert.equal(placementOf(await structure("dept-eee"), "u-student-2"), undefined);
    assert.equal(placementOf(await structure(), "u-student-2")?.year, 1);

    const depts = await call(as.admin, "GET", "/students/u-student-2/departments");
    assert.deepEqual(
      depts.json().data.map((d: { id: string; year: number | null; sectionId: string | null }) => [
        d.id,
        d.year,
        d.sectionId,
      ]),
      [["dept-cit", 1, null]],
    );

    // Without fromDepartmentId the student is in both departments.
    await place("u-student-2", { departmentId: "dept-eee" });
    assert.ok(placementOf(await structure("dept-eee"), "u-student-2"));
    assert.ok(placementOf(await structure(), "u-student-2"));
    // Same from and to: nothing is removed.
    await place("u-student-2", { departmentId: "dept-eee", fromDepartmentId: "dept-eee" });
    assert.ok(placementOf(await structure("dept-eee"), "u-student-2"));
  });

  test("rejects bad sections, years, students and non-admins", async () => {
    expectError(
      await place("u-student-1", { departmentId: "dept-eee", sectionId: "sec-cit-1-a" }),
      400,
      "INVALID_SECTION",
    );
    expectError(
      await place("u-student-1", { departmentId: "dept-cit", sectionId: "nope" }),
      400,
      "INVALID_SECTION",
    );
    expectError(await place("u-student-1", { departmentId: "dept-cit", year: 4 }), 400, "VALIDATION_ERROR");
    expectError(await place("u-student-1", { departmentId: "dept-cnc", year: 2 }), 400, "VALIDATION_ERROR");
    expectError(await place("u-student-1", { departmentId: "dept-cit", year: 0 }), 400, "VALIDATION_ERROR");
    expectError(await place("u-teacher-1", { departmentId: "dept-cit" }), 404, "NOT_FOUND");
    expectError(await place("nobody", { departmentId: "dept-cit" }), 404, "NOT_FOUND");
    expectError(await place("u-student-1", { departmentId: "nope" }), 404, "NOT_FOUND");
    expectError(await place("u-student-1", {}), 400, "INVALID_BODY");
    expectError(
      await place("u-student-1", { departmentId: "dept-cit" }, as.teacher),
      403,
      "FORBIDDEN",
    );
  });

  test("department enrollment returns year and sectionId", async () => {
    const res = await call(as.admin, "POST", "/students/u-student-3/departments", {
      departmentId: "dept-mec",
    });
    assert.equal(res.statusCode, 201, res.body);
    assert.equal(res.json().data.year, null);
    assert.equal(res.json().data.sectionId, null);
    // Re-enrolling where already placed keeps the placement.
    const again = await call(as.admin, "POST", "/students/u-student-3/departments", {
      departmentId: "dept-cit",
    });
    assert.equal(again.json().data.year, 1);
    assert.equal(again.json().data.sectionId, "sec-cit-1-a");
  });
});

describe("deleting a section", () => {
  test("keeps its students in the department and year, unassigned", async () => {
    await call(as.admin, "PUT", "/students/u-student-4/placement", {
      departmentId: "dept-cit",
      sectionId: "sec-cit-1-b",
    });
    expectError(await call(as.teacher, "DELETE", "/sections/sec-cit-1-b"), 403, "FORBIDDEN");
    const res = await call(as.admin, "DELETE", "/sections/sec-cit-1-b");
    assert.equal(res.statusCode, 200, res.body);
    assert.deepEqual(res.json().data, { success: true });

    const s = await structure();
    assert.ok(!s.sections.some((x) => x.id === "sec-cit-1-b"));
    assert.deepEqual(
      [placementOf(s, "u-student-4")?.year, placementOf(s, "u-student-4")?.sectionId],
      [1, null],
    );
    expectError(await call(as.admin, "DELETE", "/sections/sec-cit-1-b"), 404, "NOT_FOUND");
  });

  test("deleting an assigned teacher removes them from sections", async () => {
    const del = await app.inject({
      method: "DELETE",
      url: `/api/v1/admin/users/${otherTeacherId}`,
      headers: as.admin,
    });
    assert.equal(del.statusCode, 200, del.body);
    const sections: Section[] = (await call(as.admin, "GET", "/sections")).json().data;
    assert.ok(sections.every((s) => !s.teacherIds.includes(otherTeacherId)));
  });
});
