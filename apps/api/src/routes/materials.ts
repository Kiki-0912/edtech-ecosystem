// Teaching materials (videos and files) attached to a course or a section,
// either as a link or as a file uploaded straight to Vercel Blob.
//
// Uploads: POST /materials/uploads mints a short-lived Vercel Blob *client
// token* (restricted to one pathname, the content type and the size limit) and
// returns everything the client needs to PUT the bytes itself, exactly as
// `put()` from `@vercel/blob/client` does. The API never proxies file bytes.
import crypto from 'node:crypto';
import type { FastifyPluginAsync, FastifyReply } from 'fastify';
import { del } from '@vercel/blob';
import { generateClientTokenFromReadWriteToken } from '@vercel/blob/client';
import type {
  MaterialKind,
  MaterialSource,
  TeachingMaterial,
  UploadConfig,
  UploadTicket,
} from '@edtech/shared';
import type { ApiError } from '../store/db.js';
import {
  createMaterial,
  deleteMaterial,
  getCourse,
  getMaterial,
  getMaterials,
  getPlacements,
  getSection,
  getSections,
  updateMaterial,
} from '../store/db.js';
import { config } from '../config.js';
import type { Caller } from '../middleware/scope.js';
import { callerOf, managesCourse, readableCourseIds } from '../middleware/scope.js';
import { bodySchema, rejectInvalidBody } from '../middleware/validation.js';

const MAX_TITLE = 200;
const MAX_DESCRIPTION = 5000;
const MAX_FILE_NAME = 255;
const KINDS: MaterialKind[] = ['video', 'file'];
const SOURCES: MaterialSource[] = ['link', 'upload'];

/** Public Vercel Blob URLs: https://<storeId>.public.blob.vercel-storage.com/<pathname>. */
const BLOB_HOST_SUFFIX = '.public.blob.vercel-storage.com';
/** Upload endpoint and API version used by `put()` in @vercel/blob 2.9.0 (src/helpers.ts, src/api.ts). */
const BLOB_API_URL = 'https://vercel.com/api/blob';
const BLOB_API_VERSION = '13';
/** Client tokens are good for this long: enough to start a large upload, not to hoard. */
const UPLOAD_TOKEN_TTL_MS = 15 * 60 * 1000;

const OPTIONAL_STRING = { type: 'string' } as const;
const CREATE_MATERIAL_SCHEMA = {
  type: 'object',
  required: ['title', 'kind', 'source', 'url'],
  properties: {
    title: { type: 'string' },
    description: { type: 'string' },
    kind: { type: 'string' },
    source: { type: 'string' },
    url: { type: 'string' },
    fileName: OPTIONAL_STRING,
    contentType: OPTIONAL_STRING,
    sizeBytes: { type: 'integer' },
    courseId: OPTIONAL_STRING,
    sectionId: OPTIONAL_STRING,
  },
};
const UPDATE_MATERIAL_SCHEMA = {
  type: 'object',
  properties: { title: { type: 'string' }, description: { type: 'string' } },
};
const UPLOAD_TICKET_SCHEMA = {
  type: 'object',
  required: ['fileName', 'contentType', 'sizeBytes'],
  properties: {
    fileName: { type: 'string' },
    contentType: { type: 'string' },
    sizeBytes: { type: 'integer' },
    courseId: OPTIONAL_STRING,
    sectionId: OPTIONAL_STRING,
  },
};

/** Blob deletion, replaceable in tests (no network). */
export const blobStorage = {
  async delete(url: string, token: string): Promise<void> {
    await del(url, { token });
  },
};

const fail = (reply: FastifyReply, statusCode: number, code: string, message: string) =>
  reply.code(statusCode).send({ error: { code, message } } satisfies ApiError);

const isStaff = (caller: Caller | undefined) =>
  caller?.role === 'admin' || caller?.role === 'teacher';

/** The store id of a `vercel_blob_rw_<storeId>_<secret>` token (as @vercel/blob parses it). */
function blobStoreId(token: string): string {
  return token.split('_')[3] ?? '';
}

/** What the caller may read: everything (admin) or these courses and sections. */
async function visibleScope(
  caller: Caller | undefined,
): Promise<{ all: boolean; courseIds: Set<string>; sectionIds: Set<string> }> {
  if (caller?.role === 'admin') return { all: true, courseIds: new Set(), sectionIds: new Set() };
  const courseIds = await readableCourseIds(caller);
  let sectionIds = new Set<string>();
  if (caller?.role === 'teacher') {
    sectionIds = new Set((await getSections({ teacherId: caller.id })).map((s) => s.id));
  } else if (caller) {
    sectionIds = new Set(
      (await getPlacements({ studentId: caller.id }))
        .map((placement) => placement.sectionId)
        .filter((id): id is string => id !== null),
    );
  }
  return { all: false, courseIds, sectionIds };
}

type Target = { courseId: string | null; sectionId: string | null };

/**
 * Resolve exactly one of courseId / sectionId and check the caller may add
 * materials to it (admin: any; teacher: courses they teach, sections they are
 * assigned to). Sends the error and returns null when not.
 */
async function resolveTarget(
  reply: FastifyReply,
  caller: Caller | undefined,
  courseId: string | undefined,
  sectionId: string | undefined,
): Promise<Target | null> {
  if (Boolean(courseId) === Boolean(sectionId)) {
    fail(reply, 400, 'VALIDATION_ERROR', 'Give exactly one of courseId or sectionId');
    return null;
  }
  if (courseId) {
    const course = await getCourse(courseId);
    if (!course) {
      fail(reply, 404, 'NOT_FOUND', 'Course not found');
      return null;
    }
    if (!managesCourse(caller, course)) {
      fail(reply, 403, 'FORBIDDEN', 'You do not teach this course');
      return null;
    }
    return { courseId, sectionId: null };
  }
  const section = await getSection(sectionId!);
  if (!section) {
    fail(reply, 404, 'NOT_FOUND', 'Section not found');
    return null;
  }
  if (caller?.role !== 'admin' && !(caller && section.teacherIds.includes(caller.id))) {
    fail(reply, 403, 'FORBIDDEN', 'You are not assigned to this section');
    return null;
  }
  return { courseId: null, sectionId: section.id };
}

/** An absolute http(s) URL, or null. */
function parseHttpUrl(value: string): URL | null {
  try {
    const url = new URL(value.trim());
    return url.protocol === 'http:' || url.protocol === 'https:' ? url : null;
  } catch {
    return null;
  }
}

/** True for a public blob URL of the configured store (any store when no token is set). */
function isBlobUrl(url: URL): boolean {
  const host = url.hostname.toLowerCase();
  if (url.protocol !== 'https:' || !host.endsWith(BLOB_HOST_SUFFIX)) return false;
  const token = config.blobReadWriteToken;
  if (!token) return host.length > BLOB_HOST_SUFFIX.length;
  return host === `${blobStoreId(token).toLowerCase()}${BLOB_HOST_SUFFIX}`;
}

/** A file name safe for a blob pathname: [A-Za-z0-9._-], at most 100 characters. */
export function sanitizeFileName(fileName: string): string {
  const base = fileName.split(/[\\/]/).pop() ?? '';
  const safe = base
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^A-Za-z0-9._-]+/g, '-')
    .replace(/-{2,}/g, '-')
    .replace(/-+\./g, '.')
    .replace(/^[-.]+|[-.]+$/g, '');
  return safe.slice(-100) || 'file';
}

/** `type/subtype` (parameters dropped), lower-case, or null. */
function normalizeContentType(value: string): string | null {
  const type = value.split(';')[0]!.trim().toLowerCase();
  return /^[a-z0-9][a-z0-9!#$&^_.+-]*\/[a-z0-9][a-z0-9!#$&^_.+-]*$/.test(type) ? type : null;
}

const materialsRoutes: FastifyPluginAsync = async (fastify) => {
  // GET /api/v1/materials?courseId=&sectionId= - materials the caller may see, newest first
  fastify.get('/materials', async (request, reply) => {
    const caller = callerOf(request);
    const { courseId, sectionId } = request.query as { courseId?: string; sectionId?: string };
    const scope = await visibleScope(caller);
    const materials = (await getMaterials({ courseId, sectionId })).filter(
      (material: TeachingMaterial) =>
        scope.all ||
        (material.courseId !== null && scope.courseIds.has(material.courseId)) ||
        (material.sectionId !== null && scope.sectionIds.has(material.sectionId)),
    );
    return reply.send({ data: materials });
  });

  // GET /api/v1/materials/uploads/config - can this server take file uploads?
  fastify.get('/materials/uploads/config', async (_request, reply) => {
    const data: UploadConfig = {
      enabled: config.blobReadWriteToken !== null,
      maxBytes: config.materialMaxUploadBytes,
    };
    return reply.send({ data });
  });

  // POST /api/v1/materials - add a link or a finished upload (teacher of the target, or admin)
  fastify.post('/materials', bodySchema(CREATE_MATERIAL_SCHEMA), async (request, reply) => {
    const caller = callerOf(request);
    if (!isStaff(caller)) return fail(reply, 403, 'FORBIDDEN', 'Only teachers and admins add materials');
    if (rejectInvalidBody(request, reply)) return reply;
    const body = request.body as {
      title: string;
      description?: string;
      kind: string;
      source: string;
      url: string;
      fileName?: string;
      contentType?: string;
      sizeBytes?: number;
      courseId?: string;
      sectionId?: string;
    };

    const title = body.title.trim();
    if (!title || title.length > MAX_TITLE) {
      return fail(reply, 400, 'VALIDATION_ERROR', `Title must be 1-${MAX_TITLE} characters`);
    }
    const description = (body.description ?? '').trim();
    if (description.length > MAX_DESCRIPTION) {
      return fail(reply, 400, 'VALIDATION_ERROR', `Description must be at most ${MAX_DESCRIPTION} characters`);
    }
    if (!KINDS.includes(body.kind as MaterialKind)) {
      return fail(reply, 400, 'VALIDATION_ERROR', `kind must be one of: ${KINDS.join(', ')}`);
    }
    if (!SOURCES.includes(body.source as MaterialSource)) {
      return fail(reply, 400, 'VALIDATION_ERROR', `source must be one of: ${SOURCES.join(', ')}`);
    }
    if (body.sizeBytes !== undefined && body.sizeBytes < 0) {
      return fail(reply, 400, 'VALIDATION_ERROR', 'sizeBytes must not be negative');
    }
    const url = parseHttpUrl(body.url);
    if (!url) return fail(reply, 400, 'INVALID_URL', 'The URL must start with http:// or https://');
    if (body.source === 'upload' && !isBlobUrl(url)) {
      return fail(reply, 400, 'INVALID_URL', 'Uploaded files must come from this server\'s file storage');
    }

    const target = await resolveTarget(reply, caller, body.courseId, body.sectionId);
    if (!target) return reply;

    const material = await createMaterial({
      title,
      description,
      kind: body.kind as MaterialKind,
      source: body.source as MaterialSource,
      url: body.url.trim(),
      fileName: body.fileName?.trim() || null,
      contentType: body.contentType?.trim() || null,
      sizeBytes: body.sizeBytes ?? null,
      courseId: target.courseId,
      sectionId: target.sectionId,
      uploadedBy: caller!.id,
    });
    return reply.code(201).send({ data: material });
  });

  // PATCH /api/v1/materials/:id - edit title/description (uploader or admin)
  fastify.patch('/materials/:id', bodySchema(UPDATE_MATERIAL_SCHEMA), async (request, reply) => {
    const caller = callerOf(request);
    const material = await getMaterial((request.params as { id: string }).id);
    if (!material) return fail(reply, 404, 'NOT_FOUND', 'Material not found');
    if (caller?.role !== 'admin' && material.uploadedBy !== caller?.id) {
      return fail(reply, 403, 'FORBIDDEN', 'Only the uploader or an admin can edit this material');
    }
    if (rejectInvalidBody(request, reply)) return reply;
    const body = request.body as { title?: string; description?: string };
    const title = body.title?.trim();
    if (title !== undefined && (!title || title.length > MAX_TITLE)) {
      return fail(reply, 400, 'VALIDATION_ERROR', `Title must be 1-${MAX_TITLE} characters`);
    }
    const description = body.description?.trim();
    if (description !== undefined && description.length > MAX_DESCRIPTION) {
      return fail(reply, 400, 'VALIDATION_ERROR', `Description must be at most ${MAX_DESCRIPTION} characters`);
    }
    const updated = await updateMaterial(material.id, { title, description });
    if (!updated) return fail(reply, 404, 'NOT_FOUND', 'Material not found');
    return reply.send({ data: updated });
  });

  // DELETE /api/v1/materials/:id - uploader or admin; also removes an uploaded blob
  fastify.delete('/materials/:id', async (request, reply) => {
    const caller = callerOf(request);
    const material = await getMaterial((request.params as { id: string }).id);
    if (!material) return fail(reply, 404, 'NOT_FOUND', 'Material not found');
    if (caller?.role !== 'admin' && material.uploadedBy !== caller?.id) {
      return fail(reply, 403, 'FORBIDDEN', 'Only the uploader or an admin can delete this material');
    }
    await deleteMaterial(material.id);
    const token = config.blobReadWriteToken;
    if (material.source === 'upload' && token) {
      try {
        await blobStorage.delete(material.url, token);
      } catch (error) {
        request.log.warn({ err: error, url: material.url }, 'could not delete material blob');
      }
    }
    return reply.send({ data: { success: true } });
  });

  // POST /api/v1/materials/uploads - a one-file upload ticket (teacher of the target, or admin)
  fastify.post('/materials/uploads', bodySchema(UPLOAD_TICKET_SCHEMA), async (request, reply) => {
    const caller = callerOf(request);
    if (!isStaff(caller)) return fail(reply, 403, 'FORBIDDEN', 'Only teachers and admins upload materials');
    const token = config.blobReadWriteToken;
    if (!token) {
      return fail(reply, 503, 'UPLOADS_DISABLED', 'File uploads are not set up on this server');
    }
    if (rejectInvalidBody(request, reply)) return reply;
    const body = request.body as {
      fileName: string;
      contentType: string;
      sizeBytes: number;
      courseId?: string;
      sectionId?: string;
    };
    const fileName = body.fileName.trim();
    if (!fileName || fileName.length > MAX_FILE_NAME) {
      return fail(reply, 400, 'VALIDATION_ERROR', `fileName must be 1-${MAX_FILE_NAME} characters`);
    }
    const contentType = normalizeContentType(body.contentType);
    if (!contentType) {
      return fail(reply, 400, 'VALIDATION_ERROR', 'contentType must be a media type such as video/mp4');
    }
    const maxBytes = config.materialMaxUploadBytes;
    if (body.sizeBytes < 1 || body.sizeBytes > maxBytes) {
      return fail(
        reply,
        400,
        'VALIDATION_ERROR',
        `The file must be between 1 byte and ${Math.floor(maxBytes / (1024 * 1024))} MB`,
      );
    }
    const target = await resolveTarget(reply, caller, body.courseId, body.sectionId);
    if (!target) return reply;

    const targetId = (target.courseId ?? target.sectionId)!;
    const pathname = `materials/${sanitizeFileName(targetId)}/${crypto
      .randomBytes(8)
      .toString('hex')}-${sanitizeFileName(fileName)}`;
    let clientToken: string;
    try {
      clientToken = await generateClientTokenFromReadWriteToken({
        token,
        pathname,
        allowedContentTypes: [contentType],
        maximumSizeInBytes: maxBytes,
        validUntil: Date.now() + UPLOAD_TOKEN_TTL_MS,
        addRandomSuffix: false,
        allowOverwrite: false,
      });
    } catch (error) {
      request.log.error({ err: error }, 'could not mint a blob client token');
      return fail(reply, 503, 'UPLOADS_DISABLED', 'File uploads are not set up on this server');
    }

    // The same request `put(pathname, body, { access: 'public', token: clientToken,
    // contentType })` from @vercel/blob/client sends. The response is the blob JSON.
    const ticket: UploadTicket = {
      uploadUrl: `${BLOB_API_URL}/?${new URLSearchParams({ pathname }).toString()}`,
      method: 'PUT',
      headers: {
        authorization: `Bearer ${clientToken}`,
        'x-api-version': BLOB_API_VERSION,
        'x-vercel-blob-access': 'public',
        'x-vercel-blob-store-id': blobStoreId(token),
        'x-content-type': contentType,
        'x-content-length': String(body.sizeBytes),
      },
      pathname,
      maxBytes,
    };
    return reply.send({ data: ticket });
  });
};

export default materialsRoutes;
