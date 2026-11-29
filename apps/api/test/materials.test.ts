// Teaching materials and upload tickets on the seeded in-memory store. No
// network: the blob token is fake and blob deletion is stubbed.
import { after, afterEach, before, describe, test } from "node:test";
import assert from "node:assert/strict";
import type { FastifyInstance, LightMyRequestResponse } from "fastify";
import { getPayloadFromClientToken } from "@vercel/blob/client";
import type { TeachingMaterial, UploadTicket } from "@edtech/shared";
import { buildApp } from "../src/create-app";
import { blobStorage, sanitizeFileName } from "../src/routes/materials";

const PASSWORD = "password123";
const ADMIN = "+15550001005"; // u-admin-1
const TEACHER = "+15550001001"; // u-teacher-1: teaches c-001, assigned to sec-cit-1-a
const STUDENT_1 = "+15550001002"; // u-student-1: c-001, placed in sec-cit-1-a
const STUDENT_2 = "+15550001003"; // u-student-2: c-001, not in a section

const STORE_ID = "AbCdEf123456";
const FAKE_TOKEN = `vercel_blob_rw_${STORE_ID}_0123456789abcdefSECRET`;
const BLOB_URL = `https://${STORE_ID.toLowerCase()}.public.blob.vercel-storage.com/materials/c-001/abc-lecture.mp4`;

type Method = "GET" | "POST" | "PATCH" | "DELETE";
type Headers = { authorization: string };

let app: FastifyInstance;
const as: Record<string, Headers> = {};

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

async function list(who: Headers, query = ""): Promise<TeachingMaterial[]> {
  const res = await call(who, "GET", `/materials${query}`);
  assert.equal(res.statusCode, 200, res.body);
  return res.json().data;
}

const link = (fields: object = {}) => ({
  title: "Lecture 2",
  kind: "video",
  source: "link",
  url: "https://youtu.be/example",
  courseId: "c-001",
  ...fields,
});

before(async () => {
  delete process.env.BLOB_READ_WRITE_TOKEN;
  delete process.env.MATERIAL_MAX_UPLOAD_MB;
  app = await buildApp();
  as.admin = await signIn(ADMIN);
  as.teacher = await signIn(TEACHER);
  as.student1 = await signIn(STUDENT_1);
  as.student2 = await signIn(STUDENT_2);
  const created = await app.inject({
    method: "POST",
    url: "/api/v1/admin/users",
    headers: as.admin,
    payload: { displayName: "Other Teacher", phone: "+15558881001", role: "teacher", password: "teacher-pass-1" },
  });
  assert.equal(created.statusCode, 201, created.body);
  as.otherTeacher = await signIn("+15558881001", "teacher-pass-1");
});

afterEach(() => {
  delete process.env.BLOB_READ_WRITE_TOKEN;
  delete process.env.MATERIAL_MAX_UPLOAD_MB;
});

after(async () => {
  await app?.close();
});

describe("upload config", () => {
  test("is disabled without a token and reports the size limit to every role", async () => {
    for (const who of [as.admin, as.teacher, as.student1]) {
      const res = await call(who, "GET", "/materials/uploads/config");
      assert.equal(res.statusCode, 200, res.body);
      assert.deepEqual(res.json().data, { enabled: false, maxBytes: 200 * 1024 * 1024 });
    }
    process.env.BLOB_READ_WRITE_TOKEN = FAKE_TOKEN;
    process.env.MATERIAL_MAX_UPLOAD_MB = "50";
    const res = await call(as.student1, "GET", "/materials/uploads/config");
    assert.deepEqual(res.json().data, { enabled: true, maxBytes: 50 * 1024 * 1024 });
    const anonymous = await app.inject({ method: "GET", url: "/api/v1/materials/uploads/config" });
    assert.equal(anonymous.statusCode, 401);
  });
});

describe("materials visibility", () => {
  test("the seeded course video is visible to the course, not to others", async () => {
    const [seeded] = await list(as.student2);
    assert.deepEqual(Object.keys(seeded!).sort(), [
      "contentType",
      "courseId",
      "createdAt",
      "description",
      "fileName",
      "id",
      "kind",
      "sectionId",
      "sizeBytes",
      "source",
      "title",
      "uploadedBy",
      "uploadedByName",
      "url",
    ]);
    assert.equal(seeded!.id, "mat-001");
    assert.equal(seeded!.kind, "video");
    assert.equal(seeded!.source, "link");
    assert.equal(seeded!.courseId, "c-001");
    assert.equal(seeded!.sectionId, null);
    assert.equal(seeded!.uploadedByName, "Tayyab");
    assert.deepEqual((await list(as.admin)).map((m) => m.id), ["mat-001"]);
    assert.deepEqual((await list(as.teacher)).map((m) => m.id), ["mat-001"]);
    assert.deepEqual(await list(as.otherTeacher), []);
  });

  test("section materials reach the section's students and teachers only; newest first", async () => {
    const res = await call(as.teacher, "POST", "/materials", {
      title: "  Section A worksheet  ",
      description: "Do it before Friday",
      kind: "file",
      source: "link",
      url: "https://drive.google.com/file/d/xyz/view",
      sectionId: "sec-cit-1-a",
    });
    assert.equal(res.statusCode, 201, res.body);
    const created: TeachingMaterial = res.json().data;
    assert.equal(created.title, "Section A worksheet");
    assert.equal(created.sectionId, "sec-cit-1-a");
    assert.equal(created.courseId, null);
    assert.equal(created.uploadedBy, "u-teacher-1");
    assert.equal(created.uploadedByName, "Tayyab");
    assert.equal(created.fileName, null);

    assert.deepEqual((await list(as.student1)).map((m) => m.id), [created.id, "mat-001"]);
    assert.deepEqual((await list(as.student2)).map((m) => m.id), ["mat-001"]);
    assert.deepEqual((await list(as.teacher)).map((m) => m.id), [created.id, "mat-001"]);
    assert.deepEqual(await list(as.otherTeacher), []);

    // Filters narrow further, and never widen visibility.
    assert.deepEqual((await list(as.student1, "?sectionId=sec-cit-1-a")).map((m) => m.id), [created.id]);
    assert.deepEqual((await list(as.student1, "?courseId=c-001")).map((m) => m.id), ["mat-001"]);
    assert.deepEqual(await list(as.student2, "?sectionId=sec-cit-1-a"), []);
  });
});

describe("adding materials", () => {
  test("only teachers of the target and admins may add", async () => {
    expectError(await call(as.student1, "POST", "/materials", link()), 403, "FORBIDDEN");
    expectError(await call(as.otherTeacher, "POST", "/materials", link()), 403, "FORBIDDEN");
    expectError(
      await call(as.otherTeacher, "POST", "/materials", link({ courseId: undefined, sectionId: "sec-cit-1-a" })),
      403,
      "FORBIDDEN",
    );
    const admin = await call(as.admin, "POST", "/materials", link({ courseId: undefined, sectionId: "sec-cit-1-b" }));
    assert.equal(admin.statusCode, 201, admin.body);
    expectError(await call(as.admin, "POST", "/materials", link({ courseId: "nope" })), 404, "NOT_FOUND");
    expectError(
      await call(as.admin, "POST", "/materials", link({ courseId: undefined, sectionId: "nope" })),
      404,
      "NOT_FOUND",
    );
  });

  test("validates the target, title, kind and source", async () => {
    const post = (fields: object) => call(as.teacher, "POST", "/materials", link(fields));
    expectError(await post({ sectionId: "sec-cit-1-a" }), 400, "VALIDATION_ERROR");
    expectError(await post({ courseId: undefined }), 400, "VALIDATION_ERROR");
    expectError(await post({ title: "  " }), 400, "VALIDATION_ERROR");
    expectError(await post({ title: "x".repeat(201) }), 400, "VALIDATION_ERROR");
    expectError(await post({ kind: "audio" }), 400, "VALIDATION_ERROR");
    expectError(await post({ source: "ftp" }), 400, "VALIDATION_ERROR");
    expectError(await post({ sizeBytes: -1 }), 400, "VALIDATION_ERROR");
    expectError(await post({ title: 7 }), 400, "INVALID_BODY");
    expectError(await call(as.teacher, "POST", "/materials", { title: "No url" }), 400, "INVALID_BODY");
  });

  test("links must be http(s); uploads must be blob-storage URLs", async () => {
    const post = (fields: object) => call(as.teacher, "POST", "/materials", link(fields));
    expectError(await post({ url: "ftp://example.org/video.mp4" }), 400, "INVALID_URL");
    expectError(await post({ url: "javascript:alert(1)" }), 400, "INVALID_URL");
    expectError(await post({ url: "not a url" }), 400, "INVALID_URL");
    const plain = await post({ url: "http://example.org/notes.pdf", kind: "file" });
    assert.equal(plain.statusCode, 201, plain.body);
    assert.equal(plain.json().data.url, "http://example.org/notes.pdf");

    const upload = (url: string) =>
      post({
        source: "upload",
        url,
        fileName: "lecture.mp4",
        contentType: "video/mp4",
        sizeBytes: 1234,
      });
    expectError(await upload("https://youtu.be/example"), 400, "INVALID_URL");
    expectError(await upload("https://public.blob.vercel-storage.com/x.mp4"), 400, "INVALID_URL");
    expectError(await upload("https://evil.example/x.public.blob.vercel-storage.com"), 400, "INVALID_URL");
    // Without a configured token any public blob store is accepted.
    const anyStore = await upload("https://otherstore.public.blob.vercel-storage.com/a.mp4");
    assert.equal(anyStore.statusCode, 201, anyStore.body);

    // With a token, only that store's host.
    process.env.BLOB_READ_WRITE_TOKEN = FAKE_TOKEN;
    expectError(await upload("https://otherstore.public.blob.vercel-storage.com/a.mp4"), 400, "INVALID_URL");
    const res = await upload(BLOB_URL);
    assert.equal(res.statusCode, 201, res.body);
    const material: TeachingMaterial = res.json().data;
    assert.equal(material.source, "upload");
    assert.equal(material.url, BLOB_URL);
    assert.equal(material.fileName, "lecture.mp4");
    assert.equal(material.contentType, "video/mp4");
    assert.equal(material.sizeBytes, 1234);
  });
});

describe("editing and deleting materials", () => {
  test("PATCH: uploader or admin", async () => {
    const created = (await call(as.teacher, "POST", "/materials", link({ title: "Draft" }))).json().data;
    expectError(await call(as.otherTeacher, "PATCH", `/materials/${created.id}`, { title: "X" }), 403, "FORBIDDEN");
    expectError(await call(as.student2, "PATCH", `/materials/${created.id}`, { title: "X" }), 403, "FORBIDDEN");
    expectError(await call(as.teacher, "PATCH", `/materials/${created.id}`, { title: " " }), 400, "VALIDATION_ERROR");
    expectError(await call(as.teacher, "PATCH", "/materials/nope", { title: "X" }), 404, "NOT_FOUND");

    const mine = await call(as.teacher, "PATCH", `/materials/${created.id}`, {
      title: " Final ",
      description: "Updated",
    });
    assert.equal(mine.statusCode, 200, mine.body);
    assert.equal(mine.json().data.title, "Final");
    assert.equal(mine.json().data.description, "Updated");
    const admin = await call(as.admin, "PATCH", `/materials/${created.id}`, { description: "" });
    assert.equal(admin.json().data.description, "");
    assert.equal(admin.json().data.title, "Final");
  });

  test("DELETE: uploader or admin; an uploaded blob is deleted too (failures ignored)", async () => {
    const deleted: string[] = [];
    const original = blobStorage.delete;
    blobStorage.delete = async (url, token) => {
      assert.equal(token, FAKE_TOKEN);
      deleted.push(url);
      throw new Error("blob service down");
    };
    try {
      process.env.BLOB_READ_WRITE_TOKEN = FAKE_TOKEN;
      const created = (
        await call(as.teacher, "POST", "/materials", link({ source: "upload", url: BLOB_URL }))
      ).json().data;
      expectError(await call(as.otherTeacher, "DELETE", `/materials/${created.id}`), 403, "FORBIDDEN");
      expectError(await call(as.student1, "DELETE", `/materials/${created.id}`), 403, "FORBIDDEN");
      const res = await call(as.teacher, "DELETE", `/materials/${created.id}`);
      assert.equal(res.statusCode, 200, res.body);
      assert.deepEqual(res.json().data, { success: true });
      assert.deepEqual(deleted, [BLOB_URL]);
      expectError(await call(as.teacher, "DELETE", `/materials/${created.id}`), 404, "NOT_FOUND");

      // Links never touch blob storage.
      const linkMaterial = (await call(as.teacher, "POST", "/materials", link())).json().data;
      assert.equal((await call(as.admin, "DELETE", `/materials/${linkMaterial.id}`)).statusCode, 200);
      assert.deepEqual(deleted, [BLOB_URL]);
    } finally {
      blobStorage.delete = original;
    }
  });

  test("deleting a section deletes its materials; an uploader cannot be deleted", async () => {
    const before = await list(as.admin, "?sectionId=sec-cit-1-b");
    assert.ok(before.length > 0);
    assert.equal((await call(as.admin, "DELETE", "/sections/sec-cit-1-b")).statusCode, 200);
    assert.deepEqual(await list(as.admin, "?sectionId=sec-cit-1-b"), []);

    const created = await app.inject({
      method: "POST",
      url: "/api/v1/admin/users",
      headers: as.admin,
      payload: { displayName: "Uploader", phone: "+15558881002", role: "teacher", password: "teacher-pass-1" },
    });
    const uploaderId: string = created.json().data.id;
    const assigned = await call(as.admin, "PATCH", "/sections/sec-cit-1-a", {
      teacherIds: ["u-teacher-1", uploaderId],
    });
    assert.equal(assigned.statusCode, 200, assigned.body);
    const uploader = await signIn("+15558881002", "teacher-pass-1");
    const material = await call(uploader, "POST", "/materials", link({ courseId: undefined, sectionId: "sec-cit-1-a" }));
    assert.equal(material.statusCode, 201, material.body);
    expectError(await call(as.admin, "DELETE", `/admin/users/${uploaderId}`), 409, "USER_IN_USE");
  });
});

describe("upload tickets", () => {
  const ticket = (fields: object = {}, who = as.teacher) =>
    call(who, "POST", "/materials/uploads", {
      fileName: "Week 3 - Lecture (final).mp4",
      contentType: "video/mp4",
      sizeBytes: 5_000_000,
      courseId: "c-001",
      ...fields,
    });

  test("are 503 UPLOADS_DISABLED without a token", async () => {
    const res = await ticket();
    expectError(res, 503, "UPLOADS_DISABLED");
    assert.equal(res.json().error.message, "File uploads are not set up on this server");
    expectError(await ticket({}, as.student1), 403, "FORBIDDEN");
  });

  test("carry a client token restricted to the pathname, type and size", async () => {
    process.env.BLOB_READ_WRITE_TOKEN = FAKE_TOKEN;
    process.env.MATERIAL_MAX_UPLOAD_MB = "100";
    const res = await ticket();
    assert.equal(res.statusCode, 200, res.body);
    const data: UploadTicket = res.json().data;
    assert.deepEqual(Object.keys(data).sort(), ["headers", "maxBytes", "method", "pathname", "uploadUrl"]);
    assert.equal(data.method, "PUT");
    assert.equal(data.maxBytes, 100 * 1024 * 1024);
    assert.match(data.pathname, /^materials\/c-001\/[0-9a-f]{16}-Week-3-Lecture-final\.mp4$/);
    assert.equal(
      data.uploadUrl,
      `https://vercel.com/api/blob/?pathname=${encodeURIComponent(data.pathname)}`,
    );
    assert.deepEqual(Object.keys(data.headers).sort(), [
      "authorization",
      "x-api-version",
      "x-content-length",
      "x-content-type",
      "x-vercel-blob-access",
      "x-vercel-blob-store-id",
    ]);
    assert.equal(data.headers["x-api-version"], "13");
    assert.equal(data.headers["x-vercel-blob-access"], "public");
    assert.equal(data.headers["x-vercel-blob-store-id"], STORE_ID);
    assert.equal(data.headers["x-content-type"], "video/mp4");
    assert.equal(data.headers["x-content-length"], "5000000");

    const clientToken = data.headers.authorization!.replace(/^Bearer /, "");
    assert.ok(clientToken.startsWith(`vercel_blob_client_${STORE_ID}_`));
    assert.ok(!clientToken.includes("SECRET"));
    const payload = getPayloadFromClientToken(clientToken);
    assert.equal(payload.pathname, data.pathname);
    assert.deepEqual(payload.allowedContentTypes, ["video/mp4"]);
    assert.equal(payload.maximumSizeInBytes, 100 * 1024 * 1024);
    assert.equal(payload.addRandomSuffix, false);
    assert.equal(payload.allowOverwrite, false);
    const ttl = payload.validUntil - Date.now();
    assert.ok(ttl > 10 * 60_000 && ttl <= 15 * 60_000, String(ttl));

    // Two tickets for the same file never share a pathname.
    const second: UploadTicket = (await ticket()).json().data;
    assert.notEqual(second.pathname, data.pathname);

    // Sections work for their assigned teacher; content type parameters are dropped.
    const section = await ticket({
      courseId: undefined,
      sectionId: "sec-cit-1-a",
      contentType: "Application/PDF; charset=binary",
    });
    assert.equal(section.statusCode, 200, section.body);
    assert.match(section.json().data.pathname, /^materials\/sec-cit-1-a\//);
    assert.equal(section.json().data.headers["x-content-type"], "application/pdf");
  });

  test("validate the file, the target and the caller", async () => {
    process.env.BLOB_READ_WRITE_TOKEN = FAKE_TOKEN;
    process.env.MATERIAL_MAX_UPLOAD_MB = "1";
    expectError(await ticket({ sizeBytes: 1024 * 1024 + 1 }), 400, "VALIDATION_ERROR");
    expectError(await ticket({ sizeBytes: 0 }), 400, "VALIDATION_ERROR");
    expectError(await ticket({ sizeBytes: 10, contentType: "not a type" }), 400, "VALIDATION_ERROR");
    expectError(await ticket({ sizeBytes: 10, fileName: " " }), 400, "VALIDATION_ERROR");
    expectError(await ticket({ sizeBytes: 10, sectionId: "sec-cit-1-a" }), 400, "VALIDATION_ERROR");
    expectError(await ticket({ sizeBytes: 10, courseId: "nope" }), 404, "NOT_FOUND");
    expectError(await ticket({ sizeBytes: 10 }, as.otherTeacher), 403, "FORBIDDEN");
    expectError(await ticket({ sizeBytes: "10" }), 400, "INVALID_BODY");
    const admin = await ticket({ sizeBytes: 10 }, as.admin);
    assert.equal(admin.statusCode, 200, admin.body);
  });

  test("file names are sanitised for the pathname", () => {
    assert.equal(sanitizeFileName("../../etc/passwd"), "passwd");
    assert.equal(sanitizeFileName("Résumé final.pdf"), "Resume-final.pdf");
    assert.equal(sanitizeFileName("..."), "file");
    assert.equal(sanitizeFileName(`${"a".repeat(300)}.mp4`).length, 100);
  });
});
