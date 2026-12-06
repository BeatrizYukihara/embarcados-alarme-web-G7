module.exports = {
  apps: [
    {
      name: 'ponte',
      cwd: __dirname + '/../bridge',
      script: 'src/index.js',
      max_memory_restart: '300M',
    },
  ],
};
