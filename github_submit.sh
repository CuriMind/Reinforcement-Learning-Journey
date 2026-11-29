ipconfig /flushdns

cd H:\AI_Study\deepseek_harness\reinforcement-learning-journey

git add .

# git remote add origin https://github.com/CuriMind/Reinforcement-Learning-Journey.git

git commit -m "Release v1.0.2"

git push origin main

git tag -a v1.0.2 -m "Release v1.0.2"

git push origin v1.0.2