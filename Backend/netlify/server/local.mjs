import server from './index.mjs';

const port = Number(process.env.PORT ?? 8888);
server.listen(port, '127.0.0.1', () => {
  console.log(`Orbital Lab catalog listening at http://127.0.0.1:${port}`);
});
