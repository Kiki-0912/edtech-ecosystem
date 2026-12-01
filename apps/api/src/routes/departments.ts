import type { FastifyPluginAsync, FastifyRequest } from 'fastify';
import {
  createDepartment,
  deleteDepartment,
  enrollStudentInDepartment,
  getDepartments,
  getDepartmentsByStudent,
  getStudentDepartments,
  getStudentsByDepartment,
  getUser,
  unenrollStudentFromDepartment,
  updateDepartment,
} from '../store/db.js';
import type { DepartmentCategory } from '../store/db.js';
import { authenticate } from '../middleware/auth.js';
import { visibleStudentIds } from '../middleware/scope.js';
import { TEXT, bodySchema, rejectInvalidBody } from '../middleware/validation.js';

const CATEGORIES: DepartmentCategory[] = ['3 Years', '2 Years', '6 Months', '2 Years Paramedical'];

const DEPARTMENT_PROPERTIES = {
  name: TEXT,
  code: TEXT,
  category: { type: 'string', enum: CATEGORIES },
  durationMonths: { type: 'integer', minimum: 1 },
};
const CREATE_DEPARTMENT_SCHEMA = {
  type: 'object',
  required: ['name', 'code', 'category', 'durationMonths'],
  properties: { collegeId: TEXT, ...DEPARTMENT_PROPERTIES },
};
const UPDATE_DEPARTMENT_SCHEMA = { type: 'object', properties: DEPARTMENT_PROPERTIES };
const ENROLL_SCHEMA = {
  type: 'object',
  required: ['departmentId'],
  properties: { departmentId: TEXT },
};

type AuthRequest = FastifyRequest & { user?: { id: string; role?: string } };

const departmentsRoutes: FastifyPluginAsync = async (fastify) => {
  // GET /api/v1/departments - list all departments
  fastify.get(
    '/departments',
    { preHandler: [authenticate] },
    async (request, reply) => {
      const departments = await getDepartments('col-cttc');
      return reply.send({ data: departments });
    }
  );

  // GET /api/v1/departments/:id/students - students in a department (admin
  // only: a department spans every course, and the rows carry contact details)
  fastify.get(
    '/departments/:id/students',
    { preHandler: [authenticate] },
    async (request, reply) => {
      const req = request as AuthRequest;
      if (req.user?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      const students = await getStudentsByDepartment((req.params as { id: string }).id);
      return reply.send({ data: students });
    }
  );

  // POST /api/v1/departments - create department (admin only)
  fastify.post(
    '/departments',
    { preHandler: [authenticate], ...bodySchema(CREATE_DEPARTMENT_SCHEMA) },
    async (request, reply) => {
      const req = request as AuthRequest;
      const caller = req.user;
      if (caller?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      if (rejectInvalidBody(request, reply)) return reply;
      const body = request.body as {
        collegeId?: string;
        name: string;
        code: string;
        category: DepartmentCategory;
        durationMonths: number;
      };
      const department = await createDepartment({
        collegeId: body.collegeId ?? 'col-cttc',
        name: body.name,
        code: body.code,
        category: body.category,
        durationMonths: body.durationMonths,
      });
      return reply.code(201).send({ data: department });
    }
  );

  // PUT /api/v1/departments/:id - edit department (admin only)
  fastify.put(
    '/departments/:id',
    { preHandler: [authenticate], ...bodySchema(UPDATE_DEPARTMENT_SCHEMA) },
    async (request, reply) => {
      const req = request as AuthRequest;
      const caller = req.user;
      if (caller?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      if (rejectInvalidBody(request, reply)) return reply;
      const body = request.body as Partial<{
        name: string;
        code: string;
        category: DepartmentCategory;
        durationMonths: number;
      }>;
      const department = await updateDepartment(
        (req.params as { id: string }).id,
        body,
      );
      if (!department) {
        return reply.code(404).send({
          error: { code: 'NOT_FOUND', message: 'Department not found' },
        });
      }
      return reply.send({ data: department });
    }
  );

  // DELETE /api/v1/departments/:id - delete department (admin only)
  fastify.delete(
    '/departments/:id',
    { preHandler: [authenticate] },
    async (request, reply) => {
      const req = request as AuthRequest;
      const caller = req.user;
      if (caller?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      const removed = await deleteDepartment((req.params as { id: string }).id);
      if (!removed) {
        return reply.code(404).send({
          error: { code: 'NOT_FOUND', message: 'Department not found' },
        });
      }
      return reply.send({ data: { success: true } });
    }
  );

  // GET /api/v1/students/:studentId/departments - departments for a student
  // (the student themselves, their teachers, or an admin)
  fastify.get(
    '/students/:studentId/departments',
    { preHandler: [authenticate] },
    async (request, reply) => {
      const req = request as AuthRequest;
      const studentId = (req.params as { studentId: string }).studentId;
      const visible = await visibleStudentIds(req.user);
      if (visible !== 'all' && !visible.has(studentId)) {
        return reply
          .code(403)
          .send({ error: { code: 'FORBIDDEN', message: 'You do not have access to this student' } });
      }
      const departments = await getDepartmentsByStudent(studentId);
      // Each department carries the student's year and section in it (null = not placed).
      const placements = new Map(
        (await getStudentDepartments(studentId)).map((entry) => [entry.departmentId, entry]),
      );
      return reply.send({
        data: departments.map((department) => ({
          ...department,
          year: placements.get(department.id)?.year ?? null,
          sectionId: placements.get(department.id)?.sectionId ?? null,
        })),
      });
    }
  );

  // POST /api/v1/students/:studentId/departments - enroll
  fastify.post(
    '/students/:studentId/departments',
    { preHandler: [authenticate], ...bodySchema(ENROLL_SCHEMA) },
    async (request, reply) => {
      const req = request as AuthRequest;
      const caller = req.user;
      if (caller?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      if (rejectInvalidBody(request, reply)) return reply;
      const student = await getUser((req.params as { studentId: string }).studentId);
      if (!student || student.role !== 'student') {
        return reply.code(404).send({ error: { code: 'NOT_FOUND', message: 'Student not found' } });
      }
      // An unknown departmentId is rejected by the store (400 INVALID_REFERENCE).
      const body = request.body as { departmentId: string };
      const enrollment = await enrollStudentInDepartment({
        studentId: (req.params as { studentId: string }).studentId,
        departmentId: body.departmentId,
        enrolledBy: caller?.id ?? (req.params as { studentId: string }).studentId,
      });
      return reply.code(201).send({ data: enrollment });
    }
  );

  // DELETE /api/v1/students/:studentId/departments/:departmentId - unenroll
  fastify.delete(
    '/students/:studentId/departments/:departmentId',
    { preHandler: [authenticate] },
    async (request, reply) => {
      const req = request as AuthRequest;
      const caller = req.user;
      if (caller?.role !== 'admin') {
        return reply.code(403).send({ error: { code: 'FORBIDDEN', message: 'Admin only' } });
      }
      await unenrollStudentFromDepartment(
        (req.params as { studentId: string }).studentId,
        (req.params as { departmentId: string }).departmentId,
      );
      return reply.send({ data: { success: true } });
    }
  );
};

export default departmentsRoutes;
