import React, { useState } from 'react';

export default function Login({ onLoginSuccess, onError }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');

  const handleSubmit = async (e) => {
    e.preventDefault();
    try {
      const res = await fetch('/api/auth/login', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password })
      });
      const data = await res.json();
      if (res.ok && data.success) {
        onError('Error intencional de inicio de sesión en el frontend');
      } else {
        onError(data.message || 'Credenciales inválidas');
      }
    } catch (err) {
      onError('Error de red al iniciar sesión');
    }
  };

  return (
    <div className="card" data-testid="login-card">
      <p className="eyebrow">Acceso a tu cuenta</p>
      <h2>Iniciar sesión</h2>
      <p className="card-description">Ingresa tu correo y contraseña para continuar.</p>
      <form onSubmit={handleSubmit}>
        <div className="form-group">
          <label htmlFor="login-email">Correo Electrónico</label>
          <input
            id="login-email"
            type="email"
            autoComplete="email"
            data-testid="input-login-email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            required
          />
        </div>
        <div className="form-group">
          <label htmlFor="login-password">Contraseña</label>
          <input
            id="login-password"
            type="password"
            autoComplete="current-password"
            data-testid="input-login-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            required
          />
        </div>
        <button type="submit" className="btn btn-primary" data-testid="btn-login-submit">
          Entrar
        </button>
      </form>
    </div>
  );
}
