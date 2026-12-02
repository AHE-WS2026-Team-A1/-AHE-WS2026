% train_mlp.m -- float 196-32-10 MLP, plain MATLAB, no toolbox
rng(1);
load('mnist14.mat');                         % Xtr Ytr Xte Yte (uint8)
Xtr = double(Xtr)/255;  Xte = double(Xte)/255;
ytr = double(Ytr)+1;    yte = double(Yte)+1; % labels 1..10

nIn = 196; nH = 32; nOut = 10;
W1 = randn(nH,nIn)*sqrt(2/nIn);  b1 = zeros(nH,1);
W2 = randn(nOut,nH)*sqrt(2/nH);  b2 = zeros(nOut,1);

lr = 0.1; bs = 128; epochs = 20; N = size(Xtr,1);
accHist = zeros(epochs,1);
for e = 1:epochs
    p = randperm(N);
    for i = 1:bs:N
        idx = p(i:min(i+bs-1,N));  B = numel(idx);
        X = Xtr(idx,:)';  y = ytr(idx);          % X: 196 x B

        Z1 = W1*X + b1;   A1 = max(Z1,0);        % hidden layer + ReLU
        Z2 = W2*A1 + b2;                          % output scores
        Z2 = Z2 - max(Z2,[],1);
        P  = exp(Z2);  P = P./sum(P,1);           % softmax

        dZ2 = P;
        lin = sub2ind(size(dZ2), y(:)', 1:B);
        dZ2(lin) = dZ2(lin) - 1;   dZ2 = dZ2/B;
        dW2 = dZ2*A1';   db2 = sum(dZ2,2);
        dZ1 = (W2'*dZ2).*(Z1>0);
        dW1 = dZ1*X';    db1 = sum(dZ1,2);

        W1 = W1-lr*dW1;  b1 = b1-lr*db1;
        W2 = W2-lr*dW2;  b2 = b2-lr*db2;
    end
    acc = mean(predictLabels(Xte,W1,b1,W2,b2) == yte);
    accHist(e) = 100*acc;
    fprintf('epoch %2d  test accuracy %.2f %%\n', e, 100*acc);
end
save('mlp_float.mat','W1','b1','W2','b2','acc');

figure('Name', 'Float training');
plot(1:epochs, accHist, '-o'); grid on;
xlabel('epoch'); ylabel('test accuracy (%)');
title('Float MLP 196-32-10 on MNIST 14x14');
if ~isfolder('../docs/figures'), mkdir('../docs/figures'); end
exportgraphics(gcf, '../docs/figures/float_training_accuracy.png', 'Resolution', 200, 'BackgroundColor', 'white');
drawnow; figure(gcf);

function lab = predictLabels(X,W1,b1,W2,b2)
    A1 = max(W1*X' + b1, 0);
    [~,lab] = max(W2*A1 + b2, [], 1);
    lab = lab(:);
end