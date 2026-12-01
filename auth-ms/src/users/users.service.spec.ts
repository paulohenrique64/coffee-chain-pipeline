import { hash } from 'bcryptjs';
import { NotFoundException } from '@nestjs/common';
import { UsersService } from './users.service';

jest.mock('src/prisma', () => ({ PrismaService: class {} }));

describe('UsersService', () => {
  const prisma = { user: { findUnique: jest.fn() } };
  const service = new UsersService(prisma as any);

  beforeEach(() => jest.clearAllMocks());

  it('encontra usuário com senha válida', async () => {
    const user = {
      email: 'user@test.com',
      password: await hash('12345', 4),
    };
    prisma.user.findUnique.mockResolvedValue(user);

    await expect(
      service.findUserByCredentials({ email: user.email, password: '12345' }),
    ).resolves.toBe(user);
  });

  it('rejeita usuário inexistente', async () => {
    prisma.user.findUnique.mockResolvedValue(null);

    await expect(
      service.findUserByCredentials({ email: 'none@test.com', password: '12345' }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });

  it('rejeita senha incorreta', async () => {
    prisma.user.findUnique.mockResolvedValue({
      email: 'user@test.com',
      password: await hash('correta', 4),
    });

    await expect(
      service.findUserByCredentials({ email: 'user@test.com', password: 'errada' }),
    ).rejects.toBeInstanceOf(NotFoundException);
  });
});
