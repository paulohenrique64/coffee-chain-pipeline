import { UnauthorizedException } from '@nestjs/common';
import { AuthService } from './auth.service';

jest.mock('src/users', () => ({ UsersService: class {} }));

describe('AuthService', () => {
  const users = { findUserByCredentials: jest.fn() };
  const service = new AuthService(users as any);
  const credentials = { email: 'user@test.com', password: '12345' };

  beforeEach(() => jest.clearAllMocks());

  it('autentica credenciais válidas', async () => {
    const user = { id: '1', email: credentials.email };
    users.findUserByCredentials.mockResolvedValue(user);

    await expect(service.signIn(credentials)).resolves.toBe(user);
  });

  it('rejeita credenciais inválidas', async () => {
    users.findUserByCredentials.mockRejectedValue(new Error());

    await expect(service.signIn(credentials)).rejects.toBeInstanceOf(
      UnauthorizedException,
    );
  });
});
