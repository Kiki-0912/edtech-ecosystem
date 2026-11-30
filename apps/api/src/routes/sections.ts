// Sections (per department + year), teacher assignment and student placement.
//
// Admins manage everything; teachers read department structures and the
// sections they are assigned to; students see the sections they are placed in.
import type { FastifyPluginAsync, FastifyReply, FastifyRequest } from 'fastify';
import type {
  Department as SharedDepartment,
  DepartmentStructure,
  Section,
  SectionStudent,
} from '@edtech/shared';
import type { ApiError, Department } from '../store/db.js';
import {
  createSection,
  deleteSection,
  getDepartment,
  getPlacements,
  getSection,
  getSections,
  getUser,
  getUsers,
  setStudentPlacement,
  updateSection,
} from '../store/db.js';
import { callerOf } from '../middleware/scope.js';
import { bodySchema, rejectInvalidBody } from '../middleware/validation.js';

const MAX_SECTION_NAME = 40;

const NULLABLE_ID = { type: ['string', 'null'] } as const;
const SECTION_PROPERTIES = {
  year: { type: 'integer' },
  name: { type: 'string' },
  teacherIds: { type: 'array', items: { type: 'string' } },
};
const CREATE_SECTION_SCHEMA = {
  type: 'object',
  required: ['year', 'name'],
  properties: SECTION_PROPERTIES,
};
const UPDATE_SECTION_SCHEMA = { type: 'object', properties: SECTION_PROPERTIES };
const PLACEMENT_SCHEMA = {
  type: 'object',
  required: ['departmentId'],
  properties: {
    departmentId: { type: 'string' },
    fromDepartmentId: NULLABLE_ID,
    year: { type: ['integer', 'null'] },
    sectionId: NULLABLE_ID,
  },
};

const fail = (reply: FastifyReply, statusCode: number, code: string, message: string) =>
  reply.code(statusCode).send({ error: { code, message } } satisfies ApiError);

const forbidden = (reply: FastifyReply, message = 'Insufficient role for this route') =>
  fail(reply, 403, 'FORBIDDEN', message);

/** How many years a department lasts: max(1, ceil(durationMonths / 12)). */
export function departmentYears(department: Pick<Department, 'durationMonths'>): number {
  return Math.max(1, Math.ceil(department.durationMonths / 12));
}

/** Natural, case-insensitive order: "A" < "b" < "C", "2" < "10". */
export const naturalCompare = (a: string, b: string) =>
  a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' }) ||
  (a < b ? -1 : a > b ? 1 : 0);

/** Department code, then year, then name (natural). */
export function sortSections(sections: Section[]): Section[] {
  return sections.slice().sort(
    (a, b) =>
      naturalCompare(a.departmentCode, b.departmentCode) ||
      a.year - b.year ||
      naturalCompare(a.name, b.name) ||
      naturalCompare(a.id, b.id),
  );
}

/** Students A-Z by display name. */
export function sortStudents(students: SectionStudent[]): SectionStudent[] {
  return students
    .slice()
    .sort(
      (a, b) => naturalCompare(a.displayName, b.displayName) || naturalCompare(a.id, b.id),
    );
}

/** The trimmed name, or an error message. */
function checkName(value: string): { name: string } | { error: string } {
  const name = value.trim();
  if (!name) return { error: 'Section name is required' };
  if (name.length > MAX_SECTION_NAME) {
    return { error: `Section name must be at most ${MAX_SECTION_NAME} characters` };
  }
  return { name };
}

function checkYear(year: number, department: Department): string | null {
  const years = departmentYears(department);
  if (year < 1 || year > years) {
    return `Year must be between 1 and ${years} for ${department.code}`;
  }
  return null;
}

/** Ids that are not active teachers. */
async function invalidTeacherIds(teacherIds: string[]): Promise<string[]> {
  const teachers = new Set(
    (await getUsers())
      .filter((user) => user.role === 'teacher' && user.isActive !== false)
      .map((user) => user.id),
  );
  return teacherIds.filter((id) => !teachers.has(id));
}

/** True if another section of the department + year has this name (case-insensitive). */
async function nameTaken(
  departmentId: string,
  year: number,
  name: string,
  exceptId?: string,
): Promise<boolean> {
  const lower = name.toLowerCase();
  return (await getSections({ departmentId })).some(
    (section) =>
      section.id !== exceptId && section.year === year && section.name.toLowerCase() === lower,
  );
}

const sectionsRoutes: FastifyPluginAsync = async (fastify) => {
  // GET /api/v1/departments/:id/structure - years, sections and placed students
  fastify.get('/departments/:id/structure', async (request, reply) => {
    const caller = callerOf(request);
    if (caller?.role !== 'admin' && caller?.role !== 'teacher') return forbidden(reply);
    const department = await getDepartment((request.params as { id: string }).id);
    if (!department) return fail(reply, 404, 'NOT_FOUND', 'Department not found');
    const structure: DepartmentStructure = {
      department: department as SharedDepartment,
      years: departmentYears(department),
      sections: sortSections(await getSections({ departmentId: department.id })),
      students: sortStudents(await getPlacements({ departmentId: department.id })),
    };
    return reply.send({ data: structure });
  });

  // POST /api/v1/departments/:id/sections - create a section (admin)
  fastify.post(
    '/departments/:id/sections',
    bodySchema(CREATE_SECTION_SCHEMA),
    async (request, reply) => {
      if (callerOf(request)?.role !== 'admin') return forbidden(reply, 'Admin only');
      if (rejectInvalidBody(request, reply)) return reply;
      const department = await getDepartment((request.params as { id: string }).id);
      if (!department) return fail(reply, 404, 'NOT_FOUND', 'Department not found');

      const body = request.body as { year: number; name: string; teacherIds?: string[] };
      const checked = checkName(body.name);
      if ('error' in checked) return fail(reply, 400, 'VALIDATION_ERROR', checked.error);
      const yearError = checkYear(body.year, department);
      if (yearError) return fail(reply, 400, 'VALIDATION_ERROR', yearError);
      const teacherIds = body.teacherIds ?? [];
      const invalid = await invalidTeacherIds(teacherIds);
      if (invalid.length > 0) {
        return fail(reply, 400, 'INVALID_TEACHER', `Not an active teacher: ${invalid.join(', ')}`);
      }
      if (await nameTaken(department.id, body.year, checked.name)) {
        return fail(
          reply,
          409,
          'SECTION_EXISTS',
          `${department.code} year ${body.year} already has a section "${checked.name}"`,
        );
      }
      const section = await createSection({
        departmentId: department.id,
        year: body.year,
        name: checked.name,
        teacherIds,
      });
      return reply.code(201).send({ data: section });
    },
  );

  // PATCH /api/v1/sections/:id - rename, change year (students follow), assign teachers (admin)
  fastify.patch('/sections/:id', bodySchema(UPDATE_SECTION_SCHEMA), async (request, reply) => {
    if (callerOf(request)?.role !== 'admin') return forbidden(reply, 'Admin only');
    if (rejectInvalidBody(request, reply)) return reply;
    const section = await getSection((request.params as { id: string }).id);
    if (!section) return fail(reply, 404, 'NOT_FOUND', 'Section not found');
    const department = await getDepartment(section.departmentId);
    if (!department) return fail(reply, 404, 'NOT_FOUND', 'Section not found');

    const body = request.body as { year?: number; name?: string; teacherIds?: string[] };
    let name: string | undefined;
    if (body.name !== undefined) {
      const checked = checkName(body.name);
      if ('error' in checked) return fail(reply, 400, 'VALIDATION_ERROR', checked.error);
      name = checked.name;
    }
    if (body.year !== undefined) {
      const yearError = checkYear(body.year, department);
      if (yearError) return fail(reply, 400, 'VALIDATION_ERROR', yearError);
    }
    if (body.teacherIds !== undefined) {
      const invalid = await invalidTeacherIds(body.teacherIds);
      if (invalid.length > 0) {
        return fail(reply, 400, 'INVALID_TEACHER', `Not an active teacher: ${invalid.join(', ')}`);
      }
    }
    const nextName = name ?? section.name;
    const nextYear = body.year ?? section.year;
    if (await nameTaken(department.id, nextYear, nextName, section.id)) {
      return fail(
        reply,
        409,
        'SECTION_EXISTS',
        `${department.code} year ${nextYear} already has a section "${nextName}"`,
      );
    }
    const updated = await updateSection(section.id, {
      name,
      year: body.year,
      teacherIds: body.teacherIds,
    });
    if (!updated) return fail(reply, 404, 'NOT_FOUND', 'Section not found');
    return reply.send({ data: updated });
  });

  // DELETE /api/v1/sections/:id - students stay in department + year, unassigned (admin)
  fastify.delete('/sections/:id', async (request, reply) => {
    if (callerOf(request)?.role !== 'admin') return forbidden(reply, 'Admin only');
    const removed = await deleteSection((request.params as { id: string }).id);
    if (!removed) return fail(reply, 404, 'NOT_FOUND', 'Section not found');
    return reply.send({ data: { success: true } });
  });

  // GET /api/v1/sections - admin: all; teacher: assigned; student: placed in
  fastify.get('/sections', async (request, reply) => {
    const caller = callerOf(request);
    if (!caller) return forbidden(reply);
    const filter =
      caller.role === 'admin'
        ? {}
        : caller.role === 'teacher'
          ? { teacherId: caller.id }
          : { studentId: caller.id };
    return reply.send({ data: sortSections(await getSections(filter)) });
  });

  // GET /api/v1/sections/:id/students - admin, or a teacher assigned to the section
  fastify.get('/sections/:id/students', async (request, reply) => {
    const caller = callerOf(request);
    if (caller?.role !== 'admin' && caller?.role !== 'teacher') return forbidden(reply);
    const section = await getSection((request.params as { id: string }).id);
    if (!section) return fail(reply, 404, 'NOT_FOUND', 'Section not found');
    if (caller.role === 'teacher' && !section.teacherIds.includes(caller.id)) {
      return forbidden(reply, 'You are not assigned to this section');
    }
    return reply.send({ data: sortStudents(await getPlacements({ sectionId: section.id })) });
  });

  // PUT /api/v1/students/:id/placement - set department / year / section (admin)
  fastify.put(
    '/students/:id/placement',
    bodySchema(PLACEMENT_SCHEMA),
    async (request: FastifyRequest, reply) => {
      const caller = callerOf(request);
      if (caller?.role !== 'admin') return forbidden(reply, 'Admin only');
      if (rejectInvalidBody(request, reply)) return reply;
      const studentId = (request.params as { id: string }).id;
      const student = await getUser(studentId);
      if (!student || student.role !== 'student') {
        return fail(reply, 404, 'NOT_FOUND', 'Student not found');
      }
      const body = request.body as {
        departmentId: string;
        fromDepartmentId?: string | null;
        year?: number | null;
        sectionId?: string | null;
      };
      const department = await getDepartment(body.departmentId);
      if (!department) return fail(reply, 404, 'NOT_FOUND', 'Department not found');

      let year = body.year ?? null;
      const sectionId = body.sectionId ?? null;
      if (sectionId) {
        const section = await getSection(sectionId);
        if (!section || section.departmentId !== department.id) {
          return fail(
            reply,
            400,
            'INVALID_SECTION',
            `Section ${sectionId} does not belong to ${department.code}`,
          );
        }
        year = section.year;
      }
      if (year !== null) {
        const yearError = checkYear(year, department);
        if (yearError) return fail(reply, 400, 'VALIDATION_ERROR', yearError);
      }
      const placement = await setStudentPlacement({
        studentId,
        departmentId: department.id,
        fromDepartmentId: body.fromDepartmentId ?? null,
        year,
        sectionId,
        placedBy: caller.id,
      });
      if (!placement) return fail(reply, 404, 'NOT_FOUND', 'Student not found');
      return reply.send({ data: placement });
    },
  );
};

export default sectionsRoutes;
